// One operator per instance. Bind only to loopback behind HTTPS. Keep the project key outside Xcode, JavaScript in
// the web view, the repository, and the app. No session contents are logged.
import { createServer } from "node:http";
import { pathToFileURL } from "node:url";

export function makeRelay(key, pairing, request = fetch) {
  if (!key || !/^ofj_live_[a-zA-Z0-9_-]{43,100}$/.test(pairing ?? "") || key === pairing) throw Error("Configure the project key and a random pairing token");
  let starts = [];
  return createServer({requestTimeout: 10000, headersTimeout: 5000}, async (req, res) => {
    res.setHeader("Cache-Control", "no-store");
    const stop = code => res.writeHead(code).end();
    if (req.method !== "POST" || req.url !== "/session" || req.headers.origin !== undefined ||
        req.headers.authorization !== "Bearer " + pairing) return stop(401);
    if (req.headers["content-type"] !== "application/sdp") return stop(415);
    try {
      let offer = "";
      for await (const chunk of req) {
        offer += chunk;
        if (offer.length > 65536) return stop(413);
      }
      if (!offer.startsWith("v=0") || !offer.includes("m=audio ") ||
          !offer.includes("m=video ") || !offer.includes("H264/")) return stop(400);
      const now = Date.now();
      starts = starts.filter(time => now - time < 60000);
      if (starts.length >= 4) return stop(429);
      starts.push(now);
      const abort = new AbortController();
      res.once("close", () => abort.abort());
      const response = await request("https://api.openai.com/v1/live/sessions", {
        method: "POST", redirect: "error", signal: AbortSignal.any([abort.signal, AbortSignal.timeout(20000)]),
        headers: { Authorization: "Bearer " + key, "Content-Type": "application/json" },
        body: JSON.stringify({
          session: {
            model: "gpt-live-1.2", store: false, delegation: { type: "client" },
            instructions: "Help inspect food from several angles. Ask for labels when unclear. Never invent nutrient values. Delegate all requests involving the journal, saved foods, preferences, research or containers. The user reviews each request in chat. Never say a change occurred before the app reports a result."
          },
          transport: { type: "webrtc", sdp: offer }
        })
      });
      if (response.status !== 201) {
        await response.body?.cancel();
        if ([401, 403, 404].includes(response.status)) return stop(403);
        return stop(response.status === 429 ? 429 : 502);
      }
      const result = await response.json();
      if (!result.session?.id || typeof result.transport?.sdp !== "string" ||
          !result.transport.sdp.startsWith("v=0") || result.transport.sdp.length > 65536) return stop(502);
      res.writeHead(201, { "Content-Type": "application/sdp" }).end(result.transport.sdp);
    } catch { stop(502); }
  });
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  makeRelay(process.env.OPENAI_API_KEY, process.env.OFJ_LIVE_PAIRING).listen(37841, "127.0.0.1");
}
