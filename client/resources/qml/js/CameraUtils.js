.pragma library

function codecDisplayName(codec) {
    if (!codec)
        return ""
    var raw = ("" + codec).replace(/ \((HW|SW)\)/, "").trim()
    var key = raw.toLowerCase()
    if (key === "hevc") return "H.265/HEVC"
    if (key === "h264") return "H.264"
    if (key === "av1") return "AV1"
    if (key === "vp9") return "VP9"
    if (key === "mjpeg") return "MJPEG"
    if (key === "mpeg4") return "MPEG-4"
    return raw.toUpperCase()
}

function parseRtspCredentials(url) {
    if (!url || url.indexOf("rtsp://") !== 0)
        return { user: "", pass: "" }

    var after = url.substring(7) // strip "rtsp://"
    var at = after.indexOf("@")
    if (at < 0)
        return { user: "", pass: "" }

    var authPart = after.substring(0, at)
    var colon = authPart.indexOf(":")
    if (colon < 0)
        return { user: "", pass: "" }

    return {
        user: authPart.substring(0, colon),
        pass: authPart.substring(colon + 1)
    }
}