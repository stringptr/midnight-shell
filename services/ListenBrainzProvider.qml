import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.I18n

// ListenBrainz backend for Scrobbler. Read-only. A user token is optional for
// public data but required for private profiles and the metadata lookup; it is
// sent as an Authorization header. apiBase can point at a compatible server.
QtObject {
    id: root

    readonly property string providerName: Tr.tr("ListenBrainz")
    readonly property string apiBase: (GlobalConfig.services.listenbrainzApiBase ?? "").trim() || "https://api.listenbrainz.org"
    readonly property string username: (GlobalConfig.services.listenbrainzUsername ?? "").trim()
    readonly property string token: (GlobalConfig.services.listenbrainzToken ?? "").trim()

    readonly property bool enabled: GlobalConfig.services.listenbrainzEnabled ?? false
    readonly property bool hasCredentials: username !== "" && token !== ""
    readonly property bool keyLooksValid: token !== ""
    readonly property string apiKey: ""
    // ListenBrainz asks clients to stay at or under one request per second.
    readonly property int minRequestIntervalMs: 1000
    readonly property int refreshIntervalMs: Math.max(10000, GlobalConfig.services.listenbrainzRefreshInterval ?? 30000)
    readonly property int recentLimit: Math.max(1, Math.min(50, GlobalConfig.services.listenbrainzRecentLimit ?? 10))

    readonly property var requestHeaders: {
        const headers = {
            "User-Agent": "MidnightShell/1.0"
        };
        if (root.token !== "")
            headers["Authorization"] = `Token ${root.token}`;
        return headers;
    }

    readonly property string profileUrl: `https://listenbrainz.org/user/${root.username}`
    readonly property int chartItemLimit: 50
    readonly property int chartPageSize: 1000
    readonly property int maxChartPages: 200

    // Learned from recent listens so detail/year lookups can reuse the MBIDs
    // instead of spending extra requests on a name search.
    property var releaseGroupIndex: ({})
    property var albumIndex: ({})

    function coverUrl(mbid: var): string {
        return mbid ? `https://coverartarchive.org/release/${mbid}/front-250` : "";
    }

    function url(path: string, params: var): string {
        let out = `${apiBase}${path}`;
        let first = true;
        for (const key in (params ?? {})) {
            const value = params[key];
            if (value === undefined || value === null || value === "")
                continue;
            out += `${first ? "?" : "&"}${encodeURIComponent(key)}=${encodeURIComponent(value)}`;
            first = false;
        }
        return out;
    }

    function get(path: string, params: var, onSuccess: var, onError: var): void {
        Requests.get(url(path, params), (text, metadata) => {
            let data;
            try {
                data = JSON.parse(text);
            } catch (e) {
                if (onError)
                    onError(Tr.tr("ListenBrainz returned an unreadable response"));
                return;
            }
            if (onSuccess)
                onSuccess(data, metadata);
        }, (message, metadata) => {
            const status = metadata?.statusCode ?? 0;
            if (onError)
                onError(classifyError(message, status));
        }, requestHeaders);
    }

    function fetchProfile(onSuccess: var, onError: var): void {
        get(`/1/user/${encodeURIComponent(username)}/listen-count`, {}, data => {
            const count = Number(data?.payload?.count ?? 0);
            get(`/1/stats/user/${encodeURIComponent(username)}/artists`, { range: "all_time", count: 1 }, stats => {
                onSuccess(buildUser(count, Number(stats?.payload?.total_artist_count ?? 0)));
            }, () => onSuccess(buildUser(count, 0)));
        }, onError);
    }

    function buildUser(listenCount: int, artistCount: int): var {
        return {
            name: username,
            realname: "",
            image: "",
            url: profileUrl,
            country: "",
            age: 0,
            subscriber: false,
            playcount: listenCount,
            artistCount: artistCount,
            albumCount: 0,
            trackCount: 0,
            registered: 0
        };
    }

    function fetchRecent(limit: int, onSuccess: var, onError: var): void {
        get(`/1/user/${encodeURIComponent(username)}/listens`, { count: limit }, data => {
            const listens = data?.payload?.listens ?? [];
            const tracks = listens.map(listen => normalizeListen(listen, false)).filter(track => track && track.name !== "");
            // Playing-now is a separate endpoint; fold it in as the first row.
            get(`/1/user/${encodeURIComponent(username)}/playing-now`, {}, nowData => {
                const current = asList(nowData?.payload?.listens)[0];
                const nowTrack = normalizeListen(current, true);
                if (nowTrack && nowTrack.name !== "")
                    tracks.unshift(nowTrack);
                onSuccess(tracks);
            }, () => onSuccess(tracks));
        }, onError);
    }

    function fetchArtist(track: var, onSuccess: var, onError: var): void {
        const mbid = track?.artistMbid ?? "";
        if (mbid === "") {
            onSuccess(null);
            return;
        }
        get("/1/metadata/artist/", { artist_mbids: mbid, inc: "tag artist" }, data => {
            const entry = asList(data)[0];
            if (!entry) {
                onSuccess(null);
                return;
            }
            const bioBits = [entry.area, entry.type, entry.begin_year].filter(bit => bit !== undefined && bit !== null && bit !== "").map(String);
            onSuccess({
                name: entry.name ?? track.artist,
                image: "",
                url: entry.rels?.["official homepage"] ?? "",
                listeners: 0,
                playcount: 0,
                tags: asList(entry.tag?.artist).map(tag => tag?.tag ?? "").filter(tag => tag !== "").slice(0, 6),
                similar: [],
                bio: bioBits.join(" · ")
            });
        }, onError);
    }

    function fetchAlbum(track: var, onSuccess: var, onError: var): void {
        const artistName = track?.artist ?? "";
        const albumName = track?.album ?? "";
        const key = `${artistName.toLowerCase()}|${albumName.toLowerCase()}`;
        const mbid = track?.releaseGroupMbid || releaseGroupIndex[key] || "";
        if (mbid === "") {
            onSuccess(null);
            return;
        }
        get("/1/metadata/release_group/", { release_group_mbids: mbid, inc: "artist tag release" }, data => {
            const entry = data?.[mbid];
            if (!entry) {
                onSuccess(null);
                return;
            }
            const group = entry.release_group ?? {};
            const release = entry.release ?? {};
            onSuccess({
                name: group.name ?? albumName,
                artist: entry.artist?.name ?? artistName,
                image: coverUrl(group.caa_release_mbid ?? release.caa_release_mbid),
                url: "",
                listeners: 0,
                playcount: 0,
                releaseDate: group.date ?? release.date ?? "",
                tracks: [],
                tags: asList(entry.tag?.release_group).map(tag => tag?.tag ?? "").filter(tag => tag !== "").slice(0, 6),
                wiki: ""
            });
        }, onError);
    }

    // No artist portraits are available from ListenBrainz/MusicBrainz.
    function fetchArtistImages(queue: var, onSuccess: var, onError: var): void {
        onSuccess({});
    }

    function nativePeriod(unit: var, value: var): string {
        const normalized = unit === "week" || unit === "year" || unit === "overall" ? unit : "month";
        if (normalized === "overall")
            return "all_time";
        if (normalized === "week")
            return value === 1 ? "week" : "";
        if (normalized === "year")
            return value === 1 ? "year" : "";
        if (value === 1)
            return "month";
        if (value === 3)
            return "quarter";
        if (value === 6)
            return "half_yearly";
        if (value === 12)
            return "year";
        return "";
    }

    function fetchNativeChart(entity: string, period: string, limit: int, queue: var, onSuccess: var, onError: var): void {
        const endpoint = entity === "artist" ? "artists" : entity === "album" ? "release-groups" : "recordings";
        const range = period === "overall" ? "all_time" : period;
        queue(function (finish) {
            get(`/1/stats/user/${encodeURIComponent(username)}/${endpoint}`, { range: range, count: limit }, data => {
                finish();
                onSuccess(normalizeStats(entity, data?.payload));
            }, message => {
                finish();
                onError(message);
            });
        });
    }

    // Exact range aggregation by paging backwards through listens with max_ts.
    function aggregateChart(entity: string, from: int, to: int, limit: int, queue: var, onProgress: var, onSuccess: var, onError: var): void {
        const totals = ({});
        let cursor = to;
        let pages = 0;

        function step(): void {
            queue(function (finish) {
                get(`/1/user/${encodeURIComponent(username)}/listens`, { count: chartPageSize, max_ts: cursor }, data => {
                    finish();
                    const listens = data?.payload?.listens ?? [];
                    if (listens.length === 0) {
                        onSuccess(finishTotals(totals, limit));
                        return;
                    }

                    let minTs = cursor;
                    for (const listen of listens) {
                        const ts = Number(listen.listened_at ?? 0);
                        if (ts > from && ts <= to)
                            accumulate(totals, entity, normalizeListen(listen, false));
                        if (ts > 0 && ts < minTs)
                            minTs = ts;
                    }

                    pages++;
                    cursor = minTs;
                    const span = to - from;
                    onProgress(span > 0 ? Math.round(Math.min(1, (to - cursor) / span) * 100) : 0, 100);

                    if (cursor <= from || pages >= maxChartPages)
                        onSuccess(finishTotals(totals, limit));
                    else
                        step();
                }, message => {
                    finish();
                    onError(message);
                });
            });
        }

        step();
    }

    // Release years are not fetched separately: that would need another request
    // per tile and ListenBrainz's stats carry no date. The engine falls back to
    // the release year only when a listen already supplied one.
    function fetchAlbumYear(artist: string, album: string, queue: var, onSuccess: var, onError: var): void {
        onSuccess("");
    }

    function fetchTrackDetail(artist: string, track: string, queue: var, onSuccess: var, onError: var): void {
        const album = albumIndex[`${artist.toLowerCase()}|${track.toLowerCase()}`] ?? "";
        onSuccess(album);
    }

    function classifyError(message: string, status: int): string {
        if (status === 401 || status === 403)
            return Tr.tr("ListenBrainz rejected the token. Check your user token.");
        if (status === 404)
            return Tr.tr("ListenBrainz user not found.");
        if (status === 429)
            return Tr.tr("ListenBrainz rate limit reached. Try again shortly.");
        if (status > 0)
            return Tr.tr("ListenBrainz request failed (HTTP %1)").arg(status);
        return message !== "" ? String(message) : Tr.tr("Could not reach ListenBrainz");
    }

    function testConnection(callback: var): void {
        if (username === "" || token === "") {
            callback(false, Tr.tr("Enter a username and a user token first"));
            return;
        }

        get("/1/validate-token", {}, data => {
            if (data?.valid) {
                callback(true, Tr.tr("Connected as %1").arg(data.user_name ?? username));
                return;
            }
            callback(false, Tr.tr("ListenBrainz rejected the token."));
        }, message => {
            callback(false, message);
        });
    }

    function asList(value: var): var {
        if (value === undefined || value === null)
            return [];
        return Array.isArray(value) ? value : [value];
    }

    function normalizeListen(listen: var, nowPlaying: bool): var {
        if (!listen)
            return null;
        const metadata = listen.track_metadata ?? {};
        const info = metadata.additional_info ?? {};
        const mapping = metadata.mbid_mapping ?? {};
        const artist = metadata.artist_name ?? mapping.artist_credit_name ?? "";
        const name = metadata.track_name ?? "";
        const album = metadata.release_name ?? "";
        const recordingMbid = mapping.recording_mbid ?? info.recording_mbid ?? "";
        const releaseMbid = mapping.release_mbid ?? info.release_mbid ?? "";
        const releaseGroupMbid = mapping.release_group_mbid ?? info.release_group_mbid ?? "";
        const artistMbid = mapping.artists?.[0]?.artist_mbid ?? mapping.artist_mbids?.[0] ?? info.artist_mbids?.[0] ?? "";

        if (artist !== "" && album !== "") {
            if (releaseGroupMbid !== "")
                releaseGroupIndex[`${artist.toLowerCase()}|${album.toLowerCase()}`] = releaseGroupMbid;
        }
        if (artist !== "" && name !== "")
            albumIndex[`${artist.toLowerCase()}|${name.toLowerCase()}`] = album;

        return {
            name: name,
            artist: artist,
            album: album,
            image: coverUrl(releaseMbid),
            url: recordingMbid !== "" ? `https://musicbrainz.org/recording/${recordingMbid}` : "",
            loved: false,
            nowPlaying: nowPlaying === true || listen.playing_now === true,
            timestamp: Number(listen.listened_at ?? 0),
            mbid: recordingMbid,
            artistMbid: artistMbid,
            releaseGroupMbid: releaseGroupMbid,
            releaseMbid: releaseMbid
        };
    }

    function normalizeStats(entity: string, payload: var): var {
        if (entity === "artist") {
            return asList(payload?.artists).map(entry => ({
                name: entry?.artist_name ?? "",
                artist: entry?.artist_name ?? "",
                album: "",
                image: "",
                url: "",
                count: Number(entry?.listen_count ?? 0),
                mbid: entry?.artist_mbid ?? ""
            })).filter(item => item.name !== "").slice(0, chartItemLimit);
        }
        if (entity === "album") {
            return asList(payload?.release_groups).map(entry => ({
                name: entry?.release_group_name ?? "",
                artist: entry?.artist_name ?? "",
                album: entry?.release_group_name ?? "",
                image: coverUrl(entry?.caa_release_mbid ?? entry?.release_mbid),
                url: "",
                count: Number(entry?.listen_count ?? 0),
                mbid: entry?.release_group_mbid ?? ""
            })).filter(item => item.name !== "").slice(0, chartItemLimit);
        }
        return asList(payload?.recordings).map(entry => ({
            name: entry?.track_name ?? "",
            artist: entry?.artist_name ?? "",
            album: entry?.release_name ?? "",
            image: coverUrl(entry?.release_mbid),
            url: "",
            count: Number(entry?.listen_count ?? 0),
            mbid: entry?.recording_mbid ?? ""
        })).filter(item => item.name !== "").slice(0, chartItemLimit);
    }

    function accumulate(totals: var, entity: string, track: var): void {
        if (!track || track.nowPlaying || track.name === "" || track.artist === "")
            return;

        let key = "";
        let name = "";
        let album = "";
        if (entity === "artist") {
            key = track.artist.toLowerCase();
            name = track.artist;
        } else if (entity === "album") {
            if (track.album === "")
                return;
            key = `${track.artist.toLowerCase()}|${track.album.toLowerCase()}`;
            name = track.album;
            album = track.album;
        } else {
            key = `${track.artist.toLowerCase()}|${track.name.toLowerCase()}|${track.album.toLowerCase()}`;
            name = track.name;
            album = track.album;
        }

        const existing = totals[key] ?? {
            name: name,
            artist: track.artist,
            album: album,
            image: "",
            url: "",
            count: 0
        };
        existing.count++;
        if (existing.image === "" && track.image !== "")
            existing.image = track.image;
        if (existing.url === "" && track.url !== "")
            existing.url = track.url;
        totals[key] = existing;
    }

    function finishTotals(totals: var, limit: int): var {
        return Object.keys(totals).map(itemKey => totals[itemKey]).sort((a, b) => {
            if (b.count !== a.count)
                return b.count - a.count;
            return String(a.name ?? "").localeCompare(String(b.name ?? ""));
        }).slice(0, limit);
    }
}