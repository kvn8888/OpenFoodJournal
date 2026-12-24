// Debug simulator only. Keep the project key outside Xcode, JavaScript in
// the web view, the repository, and the app. No session contents are logged.
import { createServer } from "node:http";
import { pathToFileURL } from "node:url";

export function makeRelay(key, pairing, request = fetch) {
  if (!key || !pairing || pairing.length < 32) throw Error("Configure the project key and a random pairing token");
  return createServer(async (req, res) => {
    res.setHeader("Cache-Control", "no-store");
    const stop = code => res.writeHead(code).end();
    if (req.method !== "POST" || req.url !== "/session" || req.headers.origin ||
        req.headers.authorization !== "Bearer " + pairing) return stop(403);
    try {
      let offer = "";
      for await (const chunk of req) {
        offer += chunk;
        if (offer.length > 65536) return stop(413);
      }
      if (!offer.startsWith("v=0") || !offer.includes("m=audio ") ||
          !offer.includes("m=video ") || !offer.includes("H264/")) return stop(400);
      const response = await request("https://api.openai.com/v1/live/sessions", {
        method: "POST", redirect: "error", signal: AbortSignal.timeout(20000),
        headers: { Authorization: "Bearer " + key, "Content-Type": "application/json" },
        body: JSON.stringify({
          session: {
            model: "gpt-live-1.2", delegation: { type: "client" },
            instructions: "Help inspect food from several angles. Ask for labels when unclear. Never invent nutrient values. Delegate all requests involving the journal, saved foods, preferences, research or containers. The user reviews each request in chat. Never say a change occurred before the app reports a result."
          },
          transport: { type: "webrtc", sdp: offer }
        })
      });
      if (response.status !== 201) return stop(response.ok ? 502 : response.status);
      const result = await response.json();
      if (!result.session?.id || !result.transport?.sdp) return stop(502);
      res.writeHead(201, { "Content-Type": "application/sdp" }).end(result.transport.sdp);
    } catch { stop(502); }
  });
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  makeRelay(process.env.OPENAI_API_KEY, process.env.OFJ_LIVE_PAIRING).listen(37841, "127.0.0.1");
}
