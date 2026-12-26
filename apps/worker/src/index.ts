import { createServer } from "node:http";

const port = Number(process.env.PORT ?? 8080);

const server = createServer((req, res) => {
  res.setHeader("content-type", "application/json; charset=utf-8");

  if (req.url === "/health" || req.url === "/ready") {
    res.writeHead(200);
    res.end(JSON.stringify({
      service: "jxtrading-worker",
      status: "healthy",
      mode: "foundation-only",
      tradingEnabled: false,
      timestamp: new Date().toISOString()
    }));
    return;
  }

  res.writeHead(404);
  res.end(JSON.stringify({ error: "Not found" }));
});

server.listen(port, "0.0.0.0", () => {
  console.log(`JXTrading worker listening on :${port} (trading disabled)`);
});
