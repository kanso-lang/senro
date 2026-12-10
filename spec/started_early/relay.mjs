// Forwards connections on one local port to another, so a spec can make a
// database appear at a port some time after an app has started looking for
// it.
//
//   node spec/started_early/relay.mjs <from> <to>
import net from "node:net";

const [from, to] = process.argv.slice(2).map(Number);
net
  .createServer((client) => {
    const server = net.connect(to, "127.0.0.1");
    client.pipe(server);
    server.pipe(client);
    client.on("error", () => server.destroy());
    server.on("error", () => client.destroy());
  })
  .listen(from, "127.0.0.1");
