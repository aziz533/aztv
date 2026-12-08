package com.aztv.player;

import android.content.Context;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Tiny local HTTP server that makes "phone as controller" work on a real TV.
 *
 * BUILD / TEST (nothing here can be verified on this Linux box — no Android
 * build, no TV, no phone): build the app on the TV device with
 * tools/build-android.sh, install it, open My Space → "التحكم من الجوال".
 * The screen must show a real http://192.168.x.x:8080/controller.html?s=NNNNNN
 * URL and a QR code. Scan it with a phone on the SAME Wi-Fi: the phone gets
 * controller.html, and its buttons must drive the TV (arrows move focus,
 * OK presses, 1-4 picks a game answer). Kill the app (back out / force stop)
 * and confirm the URL stops responding — the server must die with the app.
 *
 * HOW IT WORKS
 * - Pure java.net ServerSocket, no libraries at all (com.sun.net.httpserver
 *   does not exist on Android). One accept thread; each connection is handled
 *   on its own short-lived daemon thread and closed afterwards.
 * - Binds to the device's Wi-Fi LAN address only (first site-local IPv4 from
 *   NetworkInterface — no extra permission needed), port 8080 with automatic
 *   fallback to 8081..8090 if busy. LAN-only by construction: nothing is
 *   exposed to the internet, and sessions hold no accounts or passwords —
 *   only the current question text and one-word commands.
 * - It speaks exactly the /aztv-relay protocol the web UI already uses on
 *   the dev server (tools/devserver.py), so web/controller.html needs NO
 *   changes:
 *     GET  /                              → web/controller.html from assets
 *     GET  /aztv-lan                      → {"host": ip, "port": port}
 *     GET  /aztv-relay?s=CODE&op=get      → {"state": {...}|null} (phone polls;
 *                                            does NOT drain the command queue)
 *     POST /aztv-relay?s=CODE&op=state    → TV publishes {state}; reply drains
 *                                            and returns {"ok":true,"cmds":[...]}
 *     POST /aztv-relay?s=CODE&op=cmd      → phone queues {"cmd":{c:"up"|"down"|
 *                                            "left"|"right"|"ok"|"back"|"pick",
 *                                            i:0..3}}; reply {"ok":true}
 * - The TV side does NOT get commands pushed into the WebView. Instead the
 *   phone screen in web/js/myspace.js polls POST op=state every ~900 ms and
 *   applies the drained commands itself (synthetic keydown 1-4 for pick,
 *   AZ.nav.move for arrows, activeElement.click() for OK, AZ.back()).
 *   Polling keeps the Java side free of any WebView reference, so the server
 *   can never call into a destroyed WebView.
 * - Sessions expire after 15 minutes of inactivity (same as devserver) and
 *   are capped at 100; each command queue is capped at 20 commands.
 * - Lifecycle: MainActivity starts the server once in onCreate and stops it
 *   in onDestroy, so it runs only while the app runs. MainActivity.Bridge
 *   exposes controlUrl() so the web UI can read the real URL.
 */
public class LocalControlServer {
    private static final int FIRST_PORT = 8080;
    private static final int LAST_PORT = 8090;
    private static final int SESSION_TIMEOUT_MS = 15 * 60 * 1000;
    private static final int MAX_SESSIONS = 100;
    private static final int MAX_CMDS = 20;

    private ServerSocket serverSocket;
    private Thread acceptThread;
    private volatile boolean running;
    private String lanIp;
    private int port;
    private Context appContext;

    /** One phone session: the last published game state + queued commands. */
    private static class Session {
        String stateJson;                 // raw JSON of the state object, or null
        final List<String> cmds = new ArrayList<String>();
        long lastSeen = System.currentTimeMillis();
    }

    private final Map<String, Session> sessions = new HashMap<String, Session>();

    /** Starts the server. Returns true when it is listening on the LAN. */
    public synchronized boolean start(Context context) {
        if (running) return true;
        String ip = findLanIp();
        if (ip == null) return false;   // no Wi-Fi / LAN address: nothing to serve on
        for (int p = FIRST_PORT; p <= LAST_PORT; p++) {
            try {
                ServerSocket ss = new ServerSocket(p, 8, InetAddress.getByName(ip));
                serverSocket = ss;
                lanIp = ip;
                port = p;
                break;
            } catch (IOException ignored) { /* port busy: try the next one */ }
        }
        if (serverSocket == null) return false;
        appContext = context.getApplicationContext();
        running = true;
        acceptThread = new Thread(new Runnable() {
            @Override public void run() { acceptLoop(); }
        }, "aztv-control-server");
        acceptThread.setDaemon(true);
        acceptThread.start();
        return true;
    }

    /** Stops the server completely (called from MainActivity.onDestroy). */
    public synchronized void stop() {
        running = false;
        try { if (serverSocket != null) serverSocket.close(); } catch (IOException ignored) { }
        serverSocket = null;
        synchronized (sessions) { sessions.clear(); }
    }

    public boolean isRunning() { return running; }

    /** Real base URL for the web UI, e.g. "http://192.168.1.5:8080", or "" when down. */
    public String url() {
        return running ? "http://" + lanIp + ":" + port : "";
    }

    /** First site-local IPv4 address (Wi-Fi/LAN), or null when there is none. */
    private static String findLanIp() {
        try {
            Enumeration<NetworkInterface> ifs = NetworkInterface.getNetworkInterfaces();
            while (ifs.hasMoreElements()) {
                NetworkInterface ni = ifs.nextElement();
                if (!ni.isUp() || ni.isLoopback() || ni.isVirtual()) continue;
                Enumeration<InetAddress> addrs = ni.getInetAddresses();
                while (addrs.hasMoreElements()) {
                    InetAddress a = addrs.nextElement();
                    if (a instanceof Inet4Address && a.isSiteLocalAddress()) return a.getHostAddress();
                }
            }
        } catch (Exception ignored) { }
        return null;
    }

    private void acceptLoop() {
        while (running) {
            try {
                final Socket s = serverSocket.accept();
                Thread t = new Thread(new Runnable() {
                    @Override public void run() { handle(s); }
                }, "aztv-control-conn");
                t.setDaemon(true);
                t.start();
            } catch (IOException e) {
                if (running) { try { Thread.sleep(100); } catch (InterruptedException ignored) { } }
            }
        }
    }

    private void handle(Socket s) {
        try {
            s.setSoTimeout(10000);
            BufferedInputStream in = new BufferedInputStream(s.getInputStream());
            OutputStream out = s.getOutputStream();
            String requestLine = readLine(in);
            if (requestLine == null) return;
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) { send(out, 400, "application/json", "{\"error\":\"bad request\"}"); return; }
            String method = parts[0];
            String rawPath = parts[1];
            int contentLength = 0;
            String line;
            while ((line = readLine(in)) != null && line.length() > 0) {
                String low = line.toLowerCase(java.util.Locale.US);
                if (low.startsWith("content-length:")) {
                    try { contentLength = Integer.parseInt(line.substring(15).trim()); } catch (NumberFormatException ignored) { }
                }
            }
            byte[] body = new byte[0];
            if (contentLength > 0 && contentLength < 65536) {
                body = new byte[contentLength];
                int read = 0;
                while (read < contentLength) {
                    int n = in.read(body, read, contentLength - read);
                    if (n < 0) break;
                    read += n;
                }
                if (read < contentLength) { byte[] b2 = new byte[read]; System.arraycopy(body, 0, b2, 0, read); body = b2; }
            }
            if ("OPTIONS".equals(method)) { sendOptions(out); return; }
            dispatch(method, rawPath, body, out);
        } catch (Exception ignored) {
            // One bad connection must never take the server down.
        } finally {
            try { s.close(); } catch (IOException ignored) { }
        }
    }

    /** Reads one CRLF-terminated line (without the CRLF). Null on EOF. */
    private static String readLine(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        int c;
        while ((c = in.read()) != -1) {
            if (c == '\n') break;
            if (c != '\r') b.write(c);
        }
        if (c == -1 && b.size() == 0) return null;
        return new String(b.toByteArray(), "UTF-8");
    }

    private void dispatch(String method, String rawPath, byte[] body, OutputStream out) throws IOException {
        String path = rawPath;
        String query = "";
        int q = rawPath.indexOf('?');
        if (q >= 0) { path = rawPath.substring(0, q); query = rawPath.substring(q + 1); }
        Map<String, String> params = parseQuery(query);

        if ("/".equals(path) || "/controller.html".equals(path)) {
            if (!"GET".equals(method)) { send(out, 405, "application/json", "{\"error\":\"method\"}"); return; }
            byte[] html = readAsset("web/controller.html");
            if (html == null) { send(out, 404, "application/json", "{\"error\":\"no controller page\"}"); return; }
            sendBytes(out, 200, "text/html; charset=utf-8", html);
            return;
        }
        if ("/aztv-lan".equals(path)) {
            send(out, 200, "application/json",
                    "{\"host\":\"" + lanIp + "\",\"port\":" + port + "}");
            return;
        }
        if ("/aztv-relay".equals(path)) {
            handleRelay(method, params, body, out);
            return;
        }
        send(out, 404, "application/json", "{\"error\":\"not found\"}");
    }

    private void handleRelay(String method, Map<String, String> params, byte[] body, OutputStream out) throws IOException {
        String code = params.get("s");
        if (code == null || !code.matches("[A-Za-z0-9-]{4,16}")) {
            send(out, 400, "application/json", "{\"error\":\"bad session code\"}");
            return;
        }
        String op = params.get("op");
        if (op == null) op = "";
        if ("GET".equals(method)) {
            if (!"get".equals(op)) { send(out, 400, "application/json", "{\"error\":\"bad op\"}"); return; }
            Session s = session(code);
            if (s == null) { send(out, 503, "application/json", "{\"error\":\"too many sessions\"}"); return; }
            // Phone polling must NOT drain the TV-bound command queue.
            send(out, 200, "application/json",
                    "{\"state\":" + (s.stateJson == null ? "null" : s.stateJson) + "}");
            return;
        }
        if ("POST".equals(method)) {
            Session s = session(code);
            if (s == null) { send(out, 503, "application/json", "{\"error\":\"too many sessions\"}"); return; }
            String json = new String(body, "UTF-8").trim();
            if ("state".equals(op)) {
                // TV publishes its state and drains the queued phone commands.
                s.stateJson = extractField(json, "state");
                List<String> drained;
                synchronized (s) { drained = new ArrayList<String>(s.cmds); s.cmds.clear(); }
                StringBuilder sb = new StringBuilder("{\"ok\":true,\"cmds\":[");
                for (int i = 0; i < drained.size(); i++) { if (i > 0) sb.append(','); sb.append(drained.get(i)); }
                sb.append("]}");
                send(out, 200, "application/json", sb.toString());
                return;
            }
            if ("cmd".equals(op)) {
                String cmd = extractField(json, "cmd");
                if (cmd != null) {
                    synchronized (s) { if (s.cmds.size() < MAX_CMDS) s.cmds.add(cmd); }
                }
                send(out, 200, "application/json", "{\"ok\":true}");
                return;
            }
            send(out, 400, "application/json", "{\"error\":\"bad op\"}");
            return;
        }
        send(out, 405, "application/json", "{\"error\":\"method\"}");
    }

    /** Returns the session, creating it; null when the session cap is hit. Also prunes stale sessions. */
    private Session session(String code) {
        synchronized (sessions) {
            long now = System.currentTimeMillis();
            List<String> stale = new ArrayList<String>();
            for (Map.Entry<String, Session> e : sessions.entrySet()) {
                if (now - e.getValue().lastSeen > SESSION_TIMEOUT_MS) stale.add(e.getKey());
            }
            for (String k : stale) sessions.remove(k);
            Session s = sessions.get(code);
            if (s == null) {
                if (sessions.size() >= MAX_SESSIONS) return null;
                s = new Session();
                sessions.put(code, s);
            }
            s.lastSeen = now;
            return s;
        }
    }

    /**
     * Extracts the raw JSON value of a top-level field ("state" or "cmd") from a
     * small flat JSON object, keeping objects/arrays intact. Returns null when
     * the field is absent. No JSON library is used on purpose (org.json is
     * available, but this keeps the server free of any parsing surprises for
     * nested values — the value is passed through verbatim).
     */
    private static String extractField(String json, String field) {
        String key = "\"" + field + "\"";
        int i = json.indexOf(key);
        if (i < 0) return null;
        int colon = json.indexOf(':', i + key.length());
        if (colon < 0) return null;
        int start = colon + 1;
        while (start < json.length() && Character.isWhitespace(json.charAt(start))) start++;
        if (start >= json.length()) return null;
        char c = json.charAt(start);
        if (c == '{' || c == '[') {
            char open = c, close = c == '{' ? '}' : ']';
            int depth = 0;
            boolean inStr = false;
            for (int j = start; j < json.length(); j++) {
                char ch = json.charAt(j);
                if (inStr) { if (ch == '\\') j++; else if (ch == '"') inStr = false; }
                else if (ch == '"') inStr = true;
                else if (ch == open) depth++;
                else if (ch == close) { depth--; if (depth == 0) return json.substring(start, j + 1); }
            }
            return null;
        }
        int end = start;
        while (end < json.length() && json.charAt(end) != ',' && json.charAt(end) != '}') end++;
        return json.substring(start, end).trim();
    }

    private byte[] readAsset(String name) {
        if (appContext == null) return null;
        try {
            InputStream in = appContext.getAssets().open(name);
            ByteArrayOutputStream b = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) != -1) b.write(buf, 0, n);
            in.close();
            return b.toByteArray();
        } catch (IOException ignored) { return null; }
    }

    private static Map<String, String> parseQuery(String query) {
        Map<String, String> m = new HashMap<String, String>();
        if (query == null || query.length() == 0) return m;
        String[] pairs = query.split("&");
        for (int i = 0; i < pairs.length; i++) {
            int eq = pairs[i].indexOf('=');
            try {
                if (eq >= 0) m.put(URLDecoder.decode(pairs[i].substring(0, eq), "UTF-8"),
                        URLDecoder.decode(pairs[i].substring(eq + 1), "UTF-8"));
                else m.put(URLDecoder.decode(pairs[i], "UTF-8"), "");
            } catch (Exception ignored) { }
        }
        return m;
    }

    private static void send(OutputStream out, int status, String contentType, String body) throws IOException {
        sendBytes(out, status, contentType, body.getBytes("UTF-8"));
    }

    private static void sendBytes(OutputStream out, int status, String contentType, byte[] body) throws IOException {
        String head = "HTTP/1.1 " + status + " " + reason(status) + "\r\n"
                + "Content-Type: " + contentType + "\r\n"
                + "Content-Length: " + body.length + "\r\n"
                + "Access-Control-Allow-Origin: *\r\n"
                + "Cache-Control: no-store\r\n"
                + "Connection: close\r\n\r\n";
        out.write(head.getBytes("UTF-8"));
        out.write(body);
        out.flush();
    }

    private static void sendOptions(OutputStream out) throws IOException {
        String head = "HTTP/1.1 204 No Content\r\n"
                + "Access-Control-Allow-Origin: *\r\n"
                + "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
                + "Access-Control-Allow-Headers: Content-Type\r\n"
                + "Content-Length: 0\r\n"
                + "Connection: close\r\n\r\n";
        out.write(head.getBytes("UTF-8"));
        out.flush();
    }

    private static String reason(int status) {
        switch (status) {
            case 200: return "OK";
            case 204: return "No Content";
            case 400: return "Bad Request";
            case 404: return "Not Found";
            case 405: return "Method Not Allowed";
            case 503: return "Service Unavailable";
            default: return "";
        }
    }
}
