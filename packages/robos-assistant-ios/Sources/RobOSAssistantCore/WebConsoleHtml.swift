import Foundation

public struct ParsedHttpRequest: Equatable {
    public let method: String
    public let path: String
    public let queryParams: [String: String]
    public let headers: [String: String]
    public let body: Data

    public var bodyUtf8: String {
        String(data: body, encoding: .utf8) ?? ""
    }
}

public enum HttpProtocolHelper {
    public static func parseRequest(_ raw: Data) -> ParsedHttpRequest? {
        let sep = Data([13, 10, 13, 10])
        guard let range = raw.range(of: sep) else { return nil }
        let headStr = String(data: raw.subdata(in: 0..<range.lowerBound), encoding: .isoLatin1) ?? ""
        let lines = headStr.components(separatedBy: "\r\n")
        guard let reqLine = lines.first, !reqLine.isEmpty else { return nil }
        let reqParts = reqLine.split(separator: " ")
        guard reqParts.count >= 2 else { return nil }

        let method = String(reqParts[0]).uppercased()
        let rawTarget = String(reqParts[1])
        let pathAndQuery = rawTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(pathAndQuery[0])
        var queryParams: [String: String] = [:]
        if pathAndQuery.count > 1 {
            for pair in pathAndQuery[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let v = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                if !k.isEmpty { queryParams[k] = v }
            }
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }

        let body = raw.subdata(in: range.upperBound..<raw.count)
        return ParsedHttpRequest(method: method, path: path, queryParams: queryParams, headers: headers, body: body)
    }

    public static func expectedTotalBytesIfComplete(_ buffer: Data) -> Int? {
        let sep = Data([13, 10, 13, 10])
        guard let range = buffer.range(of: sep) else { return nil }
        let headStr = String(data: buffer.subdata(in: 0..<range.lowerBound), encoding: .isoLatin1) ?? ""
        var contentLength = 0
        for line in headStr.components(separatedBy: "\r\n").dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if k == "content-length" {
                    let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    contentLength = max(0, Int(v) ?? 0)
                }
            }
        }
        let total = range.upperBound + contentLength
        return buffer.count >= total ? total : nil
    }

    public static func checkBasicAuth(headers: [String: String], username: String, password: String) -> Bool {
        guard !password.isEmpty else { return true }
        guard let auth = headers["authorization"], auth.lowercased().hasPrefix("basic ") else { return false }
        let b64 = String(auth.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        guard let decodedData = Data(base64Encoded: b64),
              let decoded = String(data: decodedData, encoding: .utf8) else {
            return false
        }
        return decoded == "\(username):\(password)"
    }

    public static func buildHttpResponse(
        status: String = "200 OK",
        contentType: String = "application/json; charset=utf-8",
        body: Data = Data(),
        extraHeaders: [String: String] = [:]
    ) -> Data {
        var head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, DELETE, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type, Authorization\r\nConnection: close\r\n"
        for (k, v) in extraHeaders {
            head += "\(k): \(v)\r\n"
        }
        head += "\r\n"
        var out = head.data(using: .utf8) ?? Data()
        out.append(body)
        return out
    }

    public static func escapeHtml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }

    public static func buildWebConsoleHtml(config: AssistantConfig, status: AssistantRuntimeStatus) -> String {
        let title = escapeHtml(config.assistantName)
        let room = escapeHtml(config.room)
        let gate = status.actionsArmed ? "RobOS Server Connected (\(escapeHtml(status.serverHost)):\(status.serverPort))" : "Recorder Mode Only (Audio + Text)"
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(title) — \(room)</title>
        <style>
          body { background:#0d1117; color:#e6edf3; font-family:-apple-system,BlinkMacSystemFont,sans-serif; margin:0; padding:20px; }
          .wrap { max-width:900px; margin:0 auto; }
          .card { background:#161b22; border:1px solid #30363d; border-radius:12px; padding:16px; margin-bottom:14px; }
          h1 { margin:0 0 6px; color:#00bcd4; font-size:22px; }
          .pill { display:inline-block; padding:4px 10px; border-radius:999px; background:rgba(0,188,212,0.16); color:#00bcd4; font-size:12px; font-weight:600; }
          .muted { color:#8b949e; font-size:13px; }
          input { background:#0d1117; color:#e6edf3; border:1px solid #30363d; border-radius:8px; padding:9px 12px; width:70%; }
          button { background:#00bcd4; color:#041318; border:none; border-radius:8px; padding:9px 14px; font-weight:700; cursor:pointer; }
          audio { width:100%; margin-top:8px; }
          .clip { border-top:1px solid #30363d; padding-top:10px; margin-top:10px; }
        </style>
        </head>
        <body>
        <div class="wrap">
          <div class="card">
            <h1>\(title) · \(room)</h1>
            <span class="pill">\(gate)</span>
            <p class="muted">State: \(escapeHtml(status.listeningState.label)) · Clips: \(status.totalRecordings)</p>
            <p class="muted">Live 16 kHz Microphone Stream (<code>/audio.wav</code>):</p>
            <audio controls preload="none" src="/audio.wav"></audio>
          </div>
          <div class="card">
            <strong>Ask RobOS Server</strong>
            <div style="margin-top:8px;display:flex;gap:8px;">
              <input id="q" placeholder="Play a random episode of House on the Roku TV">
              <button onclick="ask()">Run</button>
            </div>
            <p id="msg" class="muted"></p>
          </div>
          <div class="card">
            <strong>Recorded Utterances (.wav + Transcript)</strong>
            <div id="list" class="muted">Loading…</div>
          </div>
        </div>
        <script>
        async function loadClips() {
          const r = await fetch('/api/recordings?limit=50').then(x => x.json());
          const box = document.getElementById('list');
          if (!r.recordings || !r.recordings.length) { box.textContent = 'No recordings yet.'; return; }
          box.innerHTML = r.recordings.map(c =>
            '<div class="clip"><div><strong>' + (c.transcript || '(audio)') + '</strong></div>' +
            (c.assistantReply ? '<div style="color:#00bcd4;margin:4px 0;">Reply: ' + c.assistantReply + '</div>' : '') +
            '<div class="muted">' + c.createdAtIso + ' · ' + c.actionStatus + (c.speakerName ? ' · ' + c.speakerName : '') + '</div>' +
            '<audio controls preload="none" src="/recordings/' + c.id + '.wav"></audio></div>'
          ).join('');
        }
        async function ask() {
          const q = document.getElementById('q').value.trim();
          if (!q) return;
          document.getElementById('msg').textContent = 'Running…';
          const r = await fetch('/api/ask', { method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify({query:q}) }).then(x => x.json());
          document.getElementById('msg').textContent = r.ok ? (r.recording?.assistantReply || 'Done') : (r.error || 'Error');
          loadClips();
        }
        loadClips();
        const es = new EventSource('/api/stream');
        es.onmessage = () => loadClips();
        </script>
        </body>
        </html>
        """
    }
}
