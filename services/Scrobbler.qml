pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n

// Read-only listening history: profile, recent listens and the artist / album
// behind a selected listen. Two providers back it — Last.fm and ListenBrainz —
// selected by services.activeScrobbler. Nothing here writes to either service.
Singleton {
    id: root

    LastfmProvider {
        id: lastfmProvider
    }

    ListenBrainzProvider {
        id: listenBrainzProvider
    }

    readonly property var provider: (GlobalConfig.services.activeScrobbler ?? "lastfm") === "listenbrainz" ? listenBrainzProvider : lastfmProvider
    readonly property string activeProviderKey: (GlobalConfig.services.activeScrobbler ?? "lastfm") === "listenbrainz" ? "listenbrainz" : "lastfm"
    readonly property string providerName: provider.providerName

    readonly property bool enabled: provider.enabled
    readonly property string username: provider.username
    readonly property bool hasCredentials: provider.hasCredentials
    readonly property bool configured: enabled && hasCredentials
    readonly property bool keyLooksValid: provider.keyLooksValid
    readonly property string apiKey: provider.apiKey ?? ""
    readonly property int refreshIntervalMs: provider.refreshIntervalMs

    property var profile: null
    property var recentTracks: []
    property int selectedIndex: 0
    property var artist: null
    property var album: null

    property bool loadingProfile: false
    property bool loadingRecent: false
    property int pendingDetails: 0

    property string error: ""
    property double lastRecentRefresh: 0
    property double lastRecentAttempt: 0
    property double lastProfileRefresh: 0
    property double lastProfileAttempt: 0
    // Bumped when credentials or the integration state change, so responses
    // for the previous account cannot repopulate the feed.
    property int feedGeneration: 0
    property int detailGeneration: 0
    property int metadataGeneration: 0

    // Dashboard and desktop widget surfaces are tracked separately. The
    // dashboard keeps the global poll timer; every widget owns its own timer.
    property int activeSurfaces: 0
    property int dashboardSurfaces: 0
    property int widgetSurfaces: 0

    // Charts are shared by every widget that requests the same range. Each
    // entry is replaced (rather than mutated) so QML bindings refresh.
    property var charts: ({})
    property var chartRefs: ({})
    property var chartJobs: ({})
    property var chartQueue: []
    property bool chartRequestActive: false
    // Monotonic id for chart jobs. Resetting the chart maps must not let an
    // old response match a new job that happens to reuse the same key.
    property int chartJobSerial: 0

    // Metadata for cover overlays. These are cached separately from charts,
    // because release years and album names rarely change.
    property var albumYears: ({})
    property var trackDetails: ({})
    property var artistImages: ({})
    property double artistImagesAt: 0

    readonly property int chartTtl: 60 * 60 * 1000
    // Serialised requests; ListenBrainz needs at least one second between them.
    readonly property int chartRequestInterval: Math.max(250, provider.minRequestIntervalMs ?? 0)
    readonly property int chartItemLimit: 50
    readonly property int metadataTtl: 24 * 60 * 60 * 1000
    readonly property int metadataErrorTtl: 5 * 60 * 1000
    readonly property int minAutoRefreshMs: 10000
    readonly property int maxTimerMs: 2147483647

    readonly property bool loadingDetails: pendingDetails > 0
    readonly property var nowPlaying: recentTracks.find(track => track.nowPlaying) ?? null
    readonly property var selectedTrack: {
        if (recentTracks.length === 0)
            return null;
        return recentTracks[Math.max(0, Math.min(selectedIndex, recentTracks.length - 1))] ?? null;
    }

    property var cache: ({})

    readonly property int profileTtl: 5 * 60 * 1000
    readonly property int recentTtl: 20 * 1000
    readonly property int detailTtl: 60 * 60 * 1000

    function acquire(): void {
        activeSurfaces++;
        dashboardSurfaces++;
        if (dashboardSurfaces === 1 && configured)
            reload(false);
    }

    function release(): void {
        activeSurfaces = Math.max(0, activeSurfaces - 1);
        dashboardSurfaces = Math.max(0, dashboardSurfaces - 1);
    }

    function acquireWidget(): void {
        activeSurfaces++;
        widgetSurfaces++;
        if (configured)
            reload(false);
    }

    function releaseWidget(): void {
        activeSurfaces = Math.max(0, activeSurfaces - 1);
        widgetSurfaces = Math.max(0, widgetSurfaces - 1);
    }

    function credentialsChanged(): void {
        cache = ({});
        error = "";
        feedGeneration++;
        detailGeneration++;
        metadataGeneration++;

        loadingProfile = false;
        loadingRecent = false;
        pendingDetails = 0;
        profile = null;
        recentTracks = [];
        artist = null;
        album = null;
        selectedIndex = 0;
        lastRecentRefresh = 0;
        lastRecentAttempt = 0;
        lastProfileRefresh = 0;
        lastProfileAttempt = 0;

        resetCharts();

        if (configured && activeSurfaces > 0)
            reload(true);
    }

    function reload(force: bool): void {
        if (!hasCredentials)
            return;
        refreshProfile(force === true);
        refreshRecent(force === true);
    }

    // Called by desktop widgets on their own timers. The feed is shared, so an
    // interval shortens the effective refresh rate; it never creates a second
    // copy of recent/profile data.
    function refreshFeed(mode: string, intervalMs: int, manual: bool): void {
        if (!configured)
            return;

        const minAge = Math.max(minAutoRefreshMs, Number(intervalMs) || 30000);
        const now = Date.now();
        const recentAge = now - (lastRecentAttempt || lastRecentRefresh);
        const profileAge = now - (lastProfileAttempt || lastProfileRefresh);

        if (manual === true || recentAge >= minAge)
            refreshRecent(true);

        if ((mode === "profile" || manual === true) && (manual === true || profileAge >= minAge))
            refreshProfile(manual === true || mode === "profile");
    }

    function defaultRefreshUnit(mode: string): string {
        return mode === "grid" ? "minute" : "second";
    }

    function defaultRefreshValue(mode: string): int {
        return mode === "grid" ? 60 : 30;
    }

    function normalizeRefreshUnit(unit: var): string {
        return unit === "minute" || unit === "hour" ? unit : "second";
    }

    function maxRefreshValue(unit: string): int {
        if (unit === "minute")
            return Math.floor(maxTimerMs / 60000);
        if (unit === "hour")
            return Math.floor(maxTimerMs / 3600000);
        return Math.floor(maxTimerMs / 1000);
    }

    function refreshIntervalMsFor(unit: var, value: var): int {
        const normalized = normalizeRefreshUnit(unit);
        const max = maxRefreshValue(normalized);
        const amount = Math.max(1, Math.min(max, Number(value) || 1));
        const factor = normalized === "hour" ? 3600000 : normalized === "minute" ? 60000 : 1000;
        return Math.max(minAutoRefreshMs, Math.min(maxTimerMs, Math.round(amount * factor)));
    }

    function refreshProfile(force: bool): void {
        if (!hasCredentials || loadingProfile)
            return;

        const key = `profile:${username.toLowerCase()}`;
        const cached = cacheGet(key, profileTtl, force === true);
        if (cached !== undefined) {
            profile = cached;
            return;
        }

        loadingProfile = true;
        lastProfileAttempt = Date.now();
        const generation = feedGeneration;
        provider.fetchProfile(data => {
            if (generation !== feedGeneration)
                return;
            loadingProfile = false;
            if (!data) {
                console.warn(`${providerName} profile request returned no user`);
                return;
            }
            lastProfileRefresh = Date.now();
            profile = data;
            cachePut(key, profile);
        }, message => {
            if (generation !== feedGeneration)
                return;
            loadingProfile = false;
            console.warn(`${providerName} profile request failed:`, sanitizeError(message));
        });
    }

    function refreshRecent(force: bool): void {
        if (!hasCredentials || loadingRecent)
            return;
        if (force !== true && Date.now() - lastRecentRefresh < 10000)
            return;

        const key = `recent:${username.toLowerCase()}`;
        const cached = cacheGet(key, recentTtl, force === true);
        if (cached !== undefined) {
            applyRecent(cached, true);
            return;
        }

        loadingRecent = true;
        lastRecentAttempt = Date.now();
        const generation = feedGeneration;
        const limit = provider.recentLimit;
        provider.fetchRecent(limit, tracks => {
            if (generation !== feedGeneration)
                return;
            loadingRecent = false;
            lastRecentRefresh = Date.now();
            cachePut(key, tracks);
            error = "";
            applyRecent(tracks, true);
        }, message => {
            if (generation !== feedGeneration)
                return;
            loadingRecent = false;
            error = sanitizeError(message);
        });
    }

    function applyRecent(tracks: var, preserveSelection: bool): void {
        const previous = preserveSelection ? trackKey(selectedTrack) : "";
        const changed = !sameRecentTracks(recentTracks, tracks);
        if (changed)
            recentTracks = tracks;

        if (tracks.length === 0)
            selectedIndex = 0;
        else if (previous !== "")
            selectedIndex = Math.max(0, tracks.findIndex(track => trackKey(track) === previous));
        else
            selectedIndex = 0;

        // Avoid rebuilding every feed widget/dashboard list when the poll
        // returned exactly the same scrobbles (the common 30s case).
        if (changed || !preserveSelection)
            loadDetails();
    }

    function sameRecentTracks(a: var, b: var): bool {
        if (!a || !b || a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            const left = a[i];
            const right = b[i];
            if (!left || !right)
                return false;
            if (left.name !== right.name || left.artist !== right.artist || left.album !== right.album || left.image !== right.image || left.url !== right.url || left.loved !== right.loved || left.nowPlaying !== right.nowPlaying || left.timestamp !== right.timestamp || left.mbid !== right.mbid)
                return false;
        }
        return true;
    }

    function trackKey(track: var): string {
        if (!track)
            return "";
        return `${track.name}|${track.artist}|${track.timestamp}`;
    }

    function selectTrack(index: int): void {
        if (index < 0 || index >= recentTracks.length || index === selectedIndex)
            return;
        selectedIndex = index;
        loadDetails();
    }

    function loadDetails(): void {
        const track = selectedTrack;
        const generation = ++detailGeneration;

        pendingDetails = 0;
        artist = null;
        album = null;

        if (!track)
            return;

        loadArtist(track, generation);
        if (track.album !== "")
            loadAlbum(track, generation);
    }

    function loadArtist(track: var, generation: int): void {
        const name = track?.artist ?? "";
        if (name === "") {
            if (generation === detailGeneration)
                artist = null;
            return;
        }

        const key = `artist:${username.toLowerCase()}:${name.toLowerCase()}`;
        const cached = cacheGet(key, detailTtl, false);
        if (cached !== undefined) {
            if (generation === detailGeneration)
                artist = cached;
            return;
        }

        pendingDetails++;
        provider.fetchArtist(track, data => {
            if (generation !== detailGeneration)
                return;
            pendingDetails = Math.max(0, pendingDetails - 1);
            if (!data)
                return;
            artist = data;
            cachePut(key, artist);
        }, message => {
            if (generation !== detailGeneration)
                return;
            pendingDetails = Math.max(0, pendingDetails - 1);
            // Detail failures are non-fatal; the recent list still works.
            console.warn(`${providerName} artist request failed:`, sanitizeError(message));
        });
    }

    function loadAlbum(track: var, generation: int): void {
        const artistName = track?.artist ?? "";
        const albumName = track?.album ?? "";
        if (artistName === "" || albumName === "") {
            if (generation === detailGeneration)
                album = null;
            return;
        }

        const key = `album:${username.toLowerCase()}:${artistName.toLowerCase()}:${albumName.toLowerCase()}`;
        const cached = cacheGet(key, detailTtl, false);
        if (cached !== undefined) {
            if (generation === detailGeneration)
                album = cached;
            return;
        }

        pendingDetails++;
        provider.fetchAlbum(track, data => {
            if (generation !== detailGeneration)
                return;
            pendingDetails = Math.max(0, pendingDetails - 1);
            if (!data)
                return;
            album = data;
            cachePut(key, album);
        }, message => {
            if (generation !== detailGeneration)
                return;
            pendingDetails = Math.max(0, pendingDetails - 1);
            console.warn(`${providerName} album request failed:`, sanitizeError(message));
        });
    }

    // ── Charts ────────────────────────────────────────────────────────────
    // Cover grids use exact scrobble aggregation for custom/bounded ranges.
    // Native provider periods are kept where they exist.

    function normalizeChartEntity(entity: var): string {
        return entity === "artist" || entity === "track" ? entity : "album";
    }

    function normalizeChartUnit(unit: var): string {
        return unit === "week" || unit === "year" || unit === "overall" ? unit : "month";
    }

    function normalizeChartValue(unit: var, value: var): int {
        const normalized = normalizeChartUnit(unit);
        if (normalized === "overall")
            return 0;
        const max = normalized === "week" ? 520 : normalized === "year" ? 50 : 120;
        return Math.max(1, Math.min(max, Math.round(Number(value) || 1)));
    }

    function nativePeriod(unit: var, value: var): string {
        return provider.nativePeriod(normalizeChartUnit(unit), normalizeChartValue(unit, value));
    }

    function chartKey(entity: var, unit: var, value: var): string {
        const normalizedUnit = normalizeChartUnit(unit);
        return `${normalizeChartEntity(entity)}:${normalizedUnit}:${normalizeChartValue(normalizedUnit, value)}`;
    }

    function chartEntry(key: string): var {
        return charts[key] ?? null;
    }

    function acquireChart(entity: var, unit: var, value: var): string {
        const key = chartKey(entity, unit, value);
        const refs = Object.assign({}, chartRefs);
        const current = refs[key] ?? { count: 0 };
        refs[key] = Object.assign({}, current, {
            count: current.count + 1,
            entity: normalizeChartEntity(entity),
            unit: normalizeChartUnit(unit),
            value: normalizeChartValue(unit, value)
        });
        chartRefs = refs;
        ensureChart(entity, unit, value);
        return key;
    }

    function releaseChart(key: string): void {
        const current = chartRefs[key];
        if (!current)
            return;
        const refs = Object.assign({}, chartRefs);
        const count = Math.max(0, current.count - 1);
        if (count === 0) {
            delete refs[key];
            const job = chartJobs[key];
            if (job)
                job.cancelled = true;
            setChart(key, {
                loading: false,
                progress: 0,
                lastAttempt: 0
            });
        } else {
            refs[key] = Object.assign({}, current, { count });
        }
        chartRefs = refs;
    }

    function ensureChart(entity: var, unit: var, value: var): void {
        if (!configured)
            return;
        const key = chartKey(entity, unit, value);
        const entry = charts[key];
        if (entry && entry.loading)
            return;
        if (entry && entry.at > 0 && Date.now() - entry.at <= chartTtl)
            return;
        refreshChart(entity, unit, value, false, 0);
    }

    function refreshChart(entity: var, unit: var, value: var, manual: bool, intervalMs: int): void {
        if (!configured)
            return;

        const normalizedEntity = normalizeChartEntity(entity);
        const normalizedUnit = normalizeChartUnit(unit);
        const normalizedValue = normalizeChartValue(normalizedUnit, value);
        const key = chartKey(normalizedEntity, normalizedUnit, normalizedValue);
        const current = charts[key] ?? null;
        const now = Date.now();

        if (current && current.loading && manual !== true)
            return;
        if (manual !== true && current && current.lastAttempt > 0) {
            const minAge = Math.max(minAutoRefreshMs, Number(intervalMs) || 0);
            if (now - current.lastAttempt < minAge)
                return;
        }

        const oldJob = chartJobs[key];
        if (oldJob)
            oldJob.cancelled = true;

        chartJobSerial += 1;
        const generation = chartJobSerial;
        chartJobs[key] = { generation: generation, cancelled: false };
        setChart(key, {
            key: key,
            entity: normalizedEntity,
            unit: normalizedUnit,
            value: normalizedValue,
            items: current?.items ?? [],
            loading: true,
            error: "",
            progress: 0,
            pagesDone: 0,
            pagesTotal: 0,
            at: current?.at ?? 0,
            lastAttempt: now,
            generation: generation,
            native: false
        });

        const period = nativePeriod(normalizedUnit, normalizedValue);
        if (normalizedEntity === "track" && normalizedUnit === "overall") {
            fetchNativeChart(key, generation, normalizedEntity, "overall");
        } else if (normalizedEntity === "track") {
            startAggregation(key, generation, normalizedEntity, normalizedUnit, normalizedValue);
        } else if (period !== "") {
            fetchNativeChart(key, generation, normalizedEntity, period);
        } else {
            startAggregation(key, generation, normalizedEntity, normalizedUnit, normalizedValue);
        }
    }

    function isChartCurrent(key: string, generation: int): bool {
        const job = chartJobs[key];
        return !!job && job.generation === generation && !job.cancelled;
    }

    function setChart(key: string, patch: var): void {
        const base = charts[key] ?? {};
        const next = Object.assign({}, charts);
        next[key] = Object.assign({}, base, patch);
        charts = next;
    }

    function setChartProgress(key: string, generation: int, done: int, total: int): void {
        if (!isChartCurrent(key, generation))
            return;
        const progress = total > 0 ? Math.max(0, Math.min(1, done / total)) : 0;
        setChart(key, {
            pagesDone: done,
            pagesTotal: total,
            progress: progress
        });
    }

    function finishChart(key: string, generation: int, items: var): void {
        if (!isChartCurrent(key, generation))
            return;
        setChart(key, {
            items: items,
            loading: false,
            error: "",
            progress: 1,
            at: Date.now()
        });
    }

    function failChart(key: string, generation: int, message: var): void {
        if (!isChartCurrent(key, generation))
            return;
        setChart(key, {
            loading: false,
            error: sanitizeError(message),
            progress: 0
        });
    }

    function fetchNativeChart(key: string, generation: int, entity: string, period: string): void {
        setChart(key, { native: true, pagesTotal: 1 });
        provider.fetchNativeChart(entity, period, chartItemLimit, queueRequest, items => {
            if (!isChartCurrent(key, generation))
                return;
            finishChart(key, generation, items);
        }, message => {
            if (!isChartCurrent(key, generation))
                return;
            failChart(key, generation, message);
        });
    }

    function startAggregation(key: string, generation: int, entity: string, unit: string, value: int): void {
        const bounds = chartBounds(unit, value);
        if (entity === "artist") {
            withArtistImages(key, generation, function () {
                runAggregation(key, generation, entity, bounds);
            });
            return;
        }
        runAggregation(key, generation, entity, bounds);
    }

    function runAggregation(key: string, generation: int, entity: string, bounds: var): void {
        provider.aggregateChart(entity, bounds.from, bounds.to, chartItemLimit, queueRequest, function (done, total) {
            setChartProgress(key, generation, done, total);
        }, function (items) {
            if (!isChartCurrent(key, generation))
                return;
            if (entity === "artist") {
                for (const item of items) {
                    const image = artistImages[String(item.artist).toLowerCase()];
                    if (image)
                        item.image = image;
                }
            }
            finishChart(key, generation, items);
        }, function (message) {
            if (!isChartCurrent(key, generation))
                return;
            failChart(key, generation, message);
        });
    }

    function chartBounds(unit: string, value: int): var {
        const end = new Date();
        const start = new Date(end.getTime());
        if (unit === "week")
            start.setDate(start.getDate() - value * 7);
        else if (unit === "year")
            start.setFullYear(start.getFullYear() - value);
        else
            start.setMonth(start.getMonth() - value);
        return {
            from: Math.floor(start.getTime() / 1000),
            to: Math.floor(end.getTime() / 1000)
        };
    }

    function withArtistImages(key: string, generation: int, next: var): void {
        if (artistImagesAt > 0 && Date.now() - artistImagesAt < metadataTtl) {
            next();
            return;
        }

        provider.fetchArtistImages(queueRequest, function (map) {
            if (!isChartCurrent(key, generation))
                return;
            artistImages = map;
            artistImagesAt = Date.now();
            next();
        }, function (message) {
            if (!isChartCurrent(key, generation))
                return;
            // Images are optional; representative track art is the fallback.
            console.warn(`${providerName} artist image request failed:`, sanitizeError(message));
            next();
        });
    }

    // ── Lazy cover metadata ──────────────────────────────────────────────
    // Album release years and missing album names are fetched only for the
    // tiles a grid is actually showing, then cached for a day.

    function albumYearKey(artist: string, album: string): string {
        return `${artist.trim().toLowerCase()}|${album.trim().toLowerCase()}`;
    }

    function trackDetailKey(artist: string, track: string): string {
        return `${artist.trim().toLowerCase()}|${track.trim().toLowerCase()}`;
    }

    function setAlbumYear(key: string, entry: var): void {
        const next = Object.assign({}, albumYears);
        next[key] = entry;
        albumYears = next;
    }

    function setTrackDetail(key: string, entry: var): void {
        const next = Object.assign({}, trackDetails);
        next[key] = entry;
        trackDetails = next;
    }

    function ensureAlbumYear(artist: string, album: string): void {
        if (!configured || artist === "" || album === "")
            return;

        const key = albumYearKey(artist, album);
        const current = albumYears[key];
        const now = Date.now();
        if (current) {
            if (current.loading)
                return;
            const ttl = current.error !== "" ? metadataErrorTtl : metadataTtl;
            if (current.at > 0 && now - current.at < ttl)
                return;
        }

        setAlbumYear(key, {
            year: current?.year ?? "",
            loading: true,
            error: "",
            at: current?.at ?? 0
        });
        const generation = metadataGeneration;
        provider.fetchAlbumYear(artist, album, queueRequest, function (year) {
            if (generation !== metadataGeneration)
                return;
            setAlbumYear(key, {
                year: year,
                loading: false,
                error: "",
                at: Date.now()
            });
        }, function (message) {
            if (generation !== metadataGeneration)
                return;
            setAlbumYear(key, {
                year: "",
                loading: false,
                error: sanitizeError(message),
                at: Date.now()
            });
        });
    }

    function ensureTrackDetails(artist: string, track: string, needYear: bool): void {
        if (!configured || artist === "" || track === "")
            return;

        const key = trackDetailKey(artist, track);
        const current = trackDetails[key];
        const now = Date.now();
        if (current) {
            if (current.loading)
                return;
            const ttl = current.error !== "" ? metadataErrorTtl : metadataTtl;
            if (current.at > 0 && now - current.at < ttl)
                return;
        }

        setTrackDetail(key, {
            album: current?.album ?? "",
            loading: true,
            error: "",
            at: current?.at ?? 0
        });
        const generation = metadataGeneration;
        provider.fetchTrackDetail(artist, track, queueRequest, function (album) {
            if (generation !== metadataGeneration)
                return;
            setTrackDetail(key, {
                album: album,
                loading: false,
                error: "",
                at: Date.now()
            });
            if (album !== "" && needYear)
                ensureAlbumYear(artist, album);
        }, function (message) {
            if (generation !== metadataGeneration)
                return;
            setTrackDetail(key, {
                album: "",
                loading: false,
                error: sanitizeError(message),
                at: Date.now()
            });
        });
    }

    function tileAlbum(item: var): string {
        if (!item)
            return "";
        if (item.album)
            return item.album;
        const detail = trackDetails[trackDetailKey(item.artist ?? "", item.name ?? "")];
        return detail?.album ?? "";
    }

    function tileYear(item: var): string {
        if (!item)
            return "";
        const album = item.album || tileAlbum(item);
        if (album === "")
            return "";
        return albumYears[albumYearKey(item.artist ?? "", album)]?.year ?? "";
    }

    function ensureTileDetails(entity: string, items: var, needAlbum: bool, needYear: bool): void {
        if (entity === "artist" || !items)
            return;
        for (const item of items) {
            if (!item)
                continue;
            if (entity === "album") {
                if (needYear)
                    ensureAlbumYear(item.artist ?? "", item.name ?? "");
                continue;
            }
            const album = item.album ?? "";
            if (album !== "") {
                if (needYear)
                    ensureAlbumYear(item.artist ?? "", album);
            } else if (needAlbum || needYear) {
                ensureTrackDetails(item.artist ?? "", item.name ?? "", needYear);
                if (needYear) {
                    const detail = trackDetails[trackDetailKey(item.artist ?? "", item.name ?? "")];
                    if (detail?.album)
                        ensureAlbumYear(item.artist ?? "", detail.album);
                }
            }
        }
    }

    function resetCharts(): void {
        for (const key in chartJobs)
            chartJobs[key].cancelled = true;
        chartJobs = ({});
        chartQueue = [];
        charts = ({});
        albumYears = ({});
        trackDetails = ({});
        artistImages = ({});
        artistImagesAt = 0;

        // Keep widget references, and restart charts that are still in use.
        for (const key in chartRefs) {
            const ref = chartRefs[key];
            if (ref && ref.count > 0)
                ensureChart(ref.entity, ref.unit, ref.value);
        }
    }

    // Serialize chart-related requests so exact aggregation, metadata lookups
    // and ListenBrainz's one-request-per-second cap are respected.
    function enqueueChartTask(task: var): void {
        const next = chartQueue.slice();
        next.push(task);
        chartQueue = next;
    }

    // Providers hand back a request-producer that takes a finish() callback.
    function queueRequest(requestFn: var): void {
        enqueueChartTask(function () {
            requestFn(finishChartTask);
        });
    }

    function runNextChartTask(): void {
        if (chartRequestActive)
            return;
        // Drop cancelled/stale tasks immediately. This matters when a range is
        // stepped quickly: the final request should not wait behind obsolete
        // tasks.
        while (chartQueue.length > 0 && !chartRequestActive) {
            const next = chartQueue.slice();
            const task = next.shift();
            chartQueue = next;
            chartRequestActive = true;
            try {
                task();
            } catch (e) {
                chartRequestActive = false;
                console.warn(`${providerName} chart task failed:`, sanitizeError(String(e)));
            }
        }
    }

    function finishChartTask(): void {
        chartRequestActive = false;
    }

    // Used by the Nexus pages. Works even while the integration is disabled, so
    // credentials can be checked before turning the surfaces on.
    function testConnection(callback: var): void {
        provider.testConnection(callback);
    }

    // Test a specific backend regardless of which one is active.
    function testProvider(key: string, callback: var): void {
        (key === "listenbrainz" ? listenBrainzProvider : lastfmProvider).testConnection(callback);
    }

    function clearCache(): void {
        cache = ({});
        metadataGeneration++;
        resetCharts();
    }

    function sanitizeError(message: string): string {
        return String(message ?? "")
            .replace(/https?:\/\/\S+/g, providerName)
            .replace(/\b(api_key|token)=[^&\s]+/gi, "$1=…")
            .replace(/\s+/g, " ")
            .trim();
    }

    function cacheGet(key: string, ttl: int, force: bool): var {
        if (force)
            return undefined;
        const entry = cache[key];
        if (!entry)
            return undefined;
        if (Date.now() - entry.at > ttl)
            return undefined;
        return entry.value;
    }

    function cachePut(key: string, value: var): void {
        cache[key] = {
            at: Date.now(),
            value: value
        };
    }

    function formatCount(value: var): string {
        const number = Math.round(Number(value));
        if (isNaN(number))
            return "0";
        const separator = Qt.locale().groupSeparator || ",";
        return number.toString().replace(/\B(?=(\d{3})+(?!\d))/g, separator);
    }

    function formatDate(uts: var): string {
        const seconds = Number(uts);
        if (!seconds || isNaN(seconds))
            return "";
        return Qt.formatDateTime(new Date(seconds * 1000), "d MMM yyyy");
    }

    function formatDuration(seconds: var): string {
        const total = Number(seconds);
        if (!total || isNaN(total))
            return "";
        const mins = Math.floor(total / 60);
        const secs = Math.floor(total % 60).toString().padStart(2, "0");
        return `${mins}:${secs}`;
    }

    function relativeTime(uts: var): string {
        const seconds = Number(uts);
        if (!seconds || isNaN(seconds))
            return "";

        const diff = Math.max(0, Math.floor(Date.now() / 1000 - seconds));
        if (diff < 60)
            return Tr.tr("Just now");

        const mins = Math.floor(diff / 60);
        if (mins < 60)
            return Tr.trCtxN("%1 min ago", "%1 mins ago", mins, "relative time").arg(mins);

        const hours = Math.floor(mins / 60);
        if (hours < 24)
            return Tr.trCtxN("%1 hour ago", "%1 hours ago", hours, "relative time").arg(hours);

        const days = Math.floor(hours / 24);
        if (days < 30)
            return Tr.trCtxN("%1 day ago", "%1 days ago", days, "relative time").arg(days);

        return formatDate(seconds);
    }

    Timer {
        id: pollTimer

        interval: Math.max(10000, root.refreshIntervalMs)
        repeat: true
        running: root.dashboardSurfaces > 0 && root.configured
        // Acquiring the dashboard should not force a request; a hover that
        // merely opens the dashboard must be able to reuse the feed cache.
        // The periodic tick still forces, since that interval is explicit.
        triggeredOnStart: false
        onTriggered: {
            root.refreshRecent(true);
            root.refreshProfile(false);
        }
    }

    Timer {
        id: chartTaskTimer

        interval: root.chartRequestInterval
        repeat: true
        running: root.chartQueue.length > 0 && !root.chartRequestActive
        onTriggered: root.runNextChartTask()
    }

    Connections {
        function onActiveScrobblerChanged(): void {
            root.credentialsChanged();
        }

        function onLastfmEnabledChanged(): void {
            root.credentialsChanged();
        }

        function onLastfmUsernameChanged(): void {
            root.credentialsChanged();
        }

        function onLastfmApiKeyChanged(): void {
            root.credentialsChanged();
        }

        function onListenbrainzEnabledChanged(): void {
            root.credentialsChanged();
        }

        function onListenbrainzUsernameChanged(): void {
            root.credentialsChanged();
        }

        function onListenbrainzTokenChanged(): void {
            root.credentialsChanged();
        }

        function onListenbrainzApiBaseChanged(): void {
            root.credentialsChanged();
        }

        target: GlobalConfig.services
    }
}