import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.I18n

// Last.fm backend for Scrobbler. Read-only, so only unsigned Web API methods
// are used and no session key is needed. Every method either calls onSuccess
// with an already-normalised value or onError with a user-facing message.
QtObject {
    id: root

    readonly property string providerName: Tr.tr("Last.fm")
    readonly property string apiBase: "https://ws.audioscrobbler.com/2.0/"
    readonly property var requestHeaders: ({
        "User-Agent": "MidnightShell/1.0"
    })

    readonly property bool enabled: GlobalConfig.services.lastfmEnabled ?? false
    readonly property string username: (GlobalConfig.services.lastfmUsername ?? "").trim()
    readonly property string apiKey: (GlobalConfig.services.lastfmApiKey ?? "").trim()
    readonly property bool hasCredentials: username !== "" && apiKey !== ""
    readonly property bool keyLooksValid: /^[0-9a-f]{32}$/i.test(apiKey)
    // Last.fm has no hard request cap of its own; the engine still serialises.
    readonly property int minRequestIntervalMs: 0
    readonly property int refreshIntervalMs: Math.max(10000, GlobalConfig.services.lastfmRefreshInterval ?? 30000)
    readonly property int recentLimit: Math.max(1, Math.min(50, GlobalConfig.services.lastfmRecentLimit ?? 10))

    readonly property int chartItemLimit: 50
    readonly property int chartPageLimit: 200
    readonly property int maxChartPages: 1000

    function apiUrl(method: string, params: var): string {
        let url = `${apiBase}?method=${encodeURIComponent(method)}&api_key=${encodeURIComponent(apiKey)}&format=json&autocorrect=1`;
        for (const key in params) {
            const value = params[key];
            if (value === undefined || value === null || value === "")
                continue;
            url += `&${encodeURIComponent(key)}=${encodeURIComponent(value)}`;
        }
        return url;
    }

    function request(method: string, params: var, onSuccess: var, onError: var): void {
        if (apiKey === "") {
            if (onError)
                onError(Tr.tr("Set up your Last.fm API key first"));
            return;
        }

        Requests.get(apiUrl(method, params), (text, metadata) => {
            let data;
            try {
                data = JSON.parse(text);
            } catch (e) {
                if (onError)
                    onError(Tr.tr("Last.fm returned an unreadable response"));
                return;
            }

            if (data && data.error) {
                if (onError)
                    onError(data.message ?? Tr.tr("Last.fm rejected the request"));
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
        request("user.getInfo", { user: username }, data => {
            if (!data || !data.user) {
                console.warn("Last.fm profile request returned no user");
                return;
            }
            onSuccess(normalizeUser(data.user));
        }, onError);
    }

    function fetchRecent(limit: int, onSuccess: var, onError: var): void {
        request("user.getRecentTracks", { user: username, limit: limit, extended: 1 }, data => {
            const raw = data?.recenttracks?.track;
            onSuccess(asList(raw).map(normalizeTrack).filter(track => track && track.name !== ""));
        }, onError);
    }

    function fetchArtist(track: var, onSuccess: var, onError: var): void {
        const name = track?.artist ?? "";
        if (name === "") {
            onSuccess(null);
            return;
        }
        request("artist.getInfo", { artist: name }, data => {
            if (!data || !data.artist) {
                onSuccess(null);
                return;
            }
            onSuccess(normalizeArtist(data.artist));
        }, onError);
    }

    function fetchAlbum(track: var, onSuccess: var, onError: var): void {
        const artistName = track?.artist ?? "";
        const albumName = track?.album ?? "";
        if (artistName === "" || albumName === "") {
            onSuccess(null);
            return;
        }
        request("album.getInfo", { artist: artistName, album: albumName }, data => {
            if (!data || !data.album) {
                onSuccess(null);
                return;
            }
            onSuccess(normalizeAlbum(data.album));
        }, onError);
    }

    // Portraits for the artist cover grid, keyed by lowercased artist name.
    function fetchArtistImages(queue: var, onSuccess: var, onError: var): void {
        queue(function (finish) {
            request("user.getTopArtists", { user: username, period: "overall", limit: 100 }, data => {
                finish();
                const map = ({});
                for (const artist of asList(data?.topartists?.artist)) {
                    const name = textOf(artist?.name);
                    if (name !== "")
                        map[name.toLowerCase()] = imageOf(artist?.image);
                }
                onSuccess(map);
            }, message => {
                finish();
                onError(message);
            });
        });
    }

    function nativePeriod(unit: var, value: var): string {
        const normalized = unit === "week" || unit === "year" || unit === "overall" ? unit : "month";
        if (normalized === "overall")
            return "overall";
        if (normalized === "week" && value === 1)
            return "7day";
        if (normalized === "month") {
            if (value === 1)
                return "1month";
            if (value === 3)
                return "3month";
            if (value === 6)
                return "6month";
            if (value === 12)
                return "12month";
        }
        if (normalized === "year" && value === 1)
            return "12month";
        return "";
    }

    function fetchNativeChart(entity: string, period: string, limit: int, queue: var, onSuccess: var, onError: var): void {
        const method = entity === "artist" ? "user.getTopArtists" : entity === "album" ? "user.getTopAlbums" : "user.getTopTracks";
        queue(function (finish) {
            request(method, { user: username, period: period, limit: limit }, data => {
                finish();
                onSuccess(normalizeTopChart(entity, data));
            }, message => {
                finish();
                onError(message);
            });
        });
    }

    // Exact range aggregation over recent scrobbles, paged through Last.fm's
    // recent-tracks endpoint. Reports progress as (done, total) pages.
    function aggregateChart(entity: string, from: int, to: int, limit: int, queue: var, onProgress: var, onSuccess: var, onError: var): void {
        const totals = ({});
        let pagesDone = 0;
        let pagesTotal = 0;

        function fetchPage(page: int): void {
            queue(function (finish) {
                request("user.getRecentTracks", {
                    user: username,
                    from: from,
                    to: to,
                    page: page,
                    limit: chartPageLimit,
                    extended: 1
                }, data => {
                    finish();
                    if (page === 1) {
                        const attr = data?.recenttracks?.["@attr"];
                        const total = Math.max(1, Math.round(Number(attr?.totalPages ?? 1)));
                        if (total > maxChartPages) {
                            onError(Tr.tr("This range is too large to load exactly. Choose Overall or a shorter range."));
                            return;
                        }
                        pagesTotal = total;
                    }
                    for (const track of asList(data?.recenttracks?.track))
                        accumulate(totals, entity, normalizeTrack(track));

                    pagesDone++;
                    onProgress(pagesDone, pagesTotal);

                    if (page < pagesTotal)
                        fetchPage(page + 1);
                    else
                        onSuccess(finishTotals(totals, limit));
                }, message => {
                    finish();
                    onError(message);
                });
            });
        }

        fetchPage(1);
    }

    function fetchAlbumYear(artist: string, album: string, queue: var, onSuccess: var, onError: var): void {
        if (artist === "" || album === "") {
            onSuccess("");
            return;
        }
        queue(function (finish) {
            request("album.getInfo", { artist: artist, album: album }, data => {
                finish();
                onSuccess(parseReleaseYear(data?.album?.releasedate));
            }, message => {
                finish();
                onError(message);
            });
        });
    }

    function fetchTrackDetail(artist: string, track: string, queue: var, onSuccess: var, onError: var): void {
        queue(function (finish) {
            request("track.getInfo", { artist: artist, track: track }, data => {
                finish();
                onSuccess(textOf(data?.track?.album?.title));
            }, message => {
                finish();
                onError(message);
            });
        });
    }

    // Works even while the integration is disabled, so the key can be checked
    // before turning the surfaces on.
    function testConnection(callback: var): void {
        if (username === "" || apiKey === "") {
            callback(false, Tr.tr("Enter a username and an API key first"));
            return;
        }

        Requests.get(apiUrl("user.getInfo", { user: username }), text => {
            let data;
            try {
                data = JSON.parse(text);
            } catch (e) {
                callback(false, Tr.tr("Last.fm returned an unreadable response"));
                return;
            }

            if (data?.user) {
                callback(true, Tr.tr("Connected as %1").arg(data.user.name ?? username));
                return;
            }

            callback(false, data?.message ?? Tr.tr("Last.fm rejected the request"));
        }, (message, metadata) => {
            const status = metadata?.statusCode ?? 0;
            callback(false, classifyError(message, status));
        }, requestHeaders);
    }

    function sanitizeError(message: string): string {
        return String(message ?? "")
            .replace(/https?:\/\/\S+\?\S+/g, "Last.fm")
            .replace(/api_key=[^&\s]+/gi, "api_key=…")
            .replace(/\s+/g, " ")
            .trim();
    }

    function classifyError(message: string, status: int): string {
        if (status === 400 || status === 403)
            return Tr.tr("Last.fm rejected the request. Check the username and API key.");
        if (status > 0)
            return Tr.tr("Last.fm request failed (HTTP %1)").arg(status);
        const clean = sanitizeError(message);
        return clean !== "" ? clean : Tr.tr("Could not reach Last.fm");
    }

    function asList(value: var): var {
        if (value === undefined || value === null)
            return [];
        return Array.isArray(value) ? value : [value];
    }

    function textOf(value: var): string {
        if (value === undefined || value === null)
            return "";
        if (typeof value === "string")
            return value;
        if (typeof value === "number")
            return String(value);
        return value["#text"] ?? value.name ?? "";
    }

    function imageOf(images: var): string {
        const list = asList(images);
        const sizes = ["mega", "extralarge", "large", "medium", "small"];

        for (const size of sizes) {
            for (const image of list) {
                if (image && image.size === size && textOf(image) !== "")
                    return textOf(image);
            }
        }

        for (const image of list) {
            const url = textOf(image);
            if (url !== "")
                return url;
        }

        return "";
    }

    function plainText(html: var): string {
        if (!html)
            return "";
        return String(html)
            .replace(/<a[^>]*>\s*Read more on Last\.fm\s*<\/a>\.?/gi, "")
            .replace(/<[^>]+>/g, " ")
            .replace(/&amp;/g, "&")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"")
            .replace(/&#39;/g, "'")
            .replace(/\s+/g, " ")
            .trim();
    }

    function parseReleaseYear(value: var): string {
        const match = String(value ?? "").match(/\b(19|20)\d{2}\b/);
        return match ? match[0] : "";
    }

    function normalizeTrack(track: var): var {
        if (!track)
            return null;
        return {
            name: textOf(track.name),
            artist: textOf(track.artist),
            album: textOf(track.album),
            image: imageOf(track.image),
            url: track.url ?? "",
            loved: track.loved === "1" || track.loved === 1 || track.loved === true,
            nowPlaying: track["@attr"]?.nowplaying === "true",
            timestamp: Number(track.date?.uts ?? 0),
            mbid: track.mbid ?? "",
            artistMbid: "",
            releaseMbid: ""
        };
    }

    function normalizeUser(user: var): var {
        return {
            name: user.name ?? "",
            realname: user.realname ?? "",
            image: imageOf(user.image),
            url: user.url ?? "",
            country: user.country ?? "",
            age: Number(user.age ?? 0),
            subscriber: user.subscriber === "1" || user.subscriber === 1 || user.subscriber === true,
            playcount: Number(user.playcount ?? 0),
            artistCount: Number(user.artist_count ?? 0),
            albumCount: Number(user.album_count ?? 0),
            trackCount: Number(user.track_count ?? 0),
            registered: Number(user.registered?.unixtime ?? 0)
        };
    }

    function normalizeArtist(artistInfo: var): var {
        return {
            name: artistInfo.name ?? "",
            image: imageOf(artistInfo.image),
            url: artistInfo.url ?? "",
            listeners: Number(artistInfo.stats?.listeners ?? 0),
            playcount: Number(artistInfo.stats?.playcount ?? 0),
            tags: asList(artistInfo.tags?.tag).map(textOf).filter(tag => tag !== "").slice(0, 6),
            similar: asList(artistInfo.similar?.artist).map(similar => ({
                name: similar?.name ?? "",
                url: similar?.url ?? "",
                image: imageOf(similar?.image)
            })).filter(similar => similar.name !== "").slice(0, 4),
            bio: plainText(artistInfo.bio?.summary ?? "")
        };
    }

    function normalizeAlbum(albumInfo: var): var {
        return {
            name: albumInfo.name ?? "",
            artist: textOf(albumInfo.artist),
            image: imageOf(albumInfo.image),
            url: albumInfo.url ?? "",
            listeners: Number(albumInfo.listeners ?? 0),
            playcount: Number(albumInfo.playcount ?? 0),
            releaseDate: albumInfo.releasedate ?? "",
            tracks: asList(albumInfo.tracks?.track).map(track => ({
                name: track?.name ?? "",
                duration: Number(track?.duration ?? 0)
            })).filter(track => track.name !== ""),
            tags: asList(albumInfo.tags?.tag).map(textOf).filter(tag => tag !== "").slice(0, 6),
            wiki: plainText(albumInfo.wiki?.summary ?? "")
        };
    }

    function normalizeTopChart(entity: string, data: var): var {
        let list = [];
        if (entity === "artist")
            list = asList(data?.topartists?.artist);
        else if (entity === "album")
            list = asList(data?.topalbums?.album);
        else
            list = asList(data?.toptracks?.track);

        return list.map(entry => {
            if (!entry)
                return null;
            const name = textOf(entry.name);
            if (name === "")
                return null;
            const artist = entity === "artist" ? name : textOf(entry.artist);
            const album = entity === "album" ? name : "";
            return {
                name: name,
                artist: artist,
                album: album,
                image: imageOf(entry.image),
                url: entry.url ?? "",
                count: Number(entry.playcount ?? 0)
            };
        }).filter(entry => entry !== null).slice(0, chartItemLimit);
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
