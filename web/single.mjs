// single.mjs: put a page and its scripts in one HTML file, which can be opened from a disk.
//
//   node web/single.mjs PAGE.html DIRECTORY > OUT.html       which nix/web.nix does
//
// The page stays as it is written. An import map says that what it imports, ./raclette.js and
// ./raclette-web.js, is found in the page itself.
import { readFileSync } from "node:fs";
const [page, directory] = process.argv.slice(2);

const imports = {};
for (const name of ["raclette.js", "raclette-web.js"])
  imports["./" + name] = "data:text/javascript;base64," + readFileSync(directory + "/" + name).toString("base64");
const html = readFileSync(page, "utf8"), at = html.indexOf('<script type="module"');
if (at < 0) throw new Error(page + ' has no <script type="module">.');
process.stdout.write(html.slice(0, at) + '<script type="importmap">' + JSON.stringify({ imports }) + "</script>\n" + html.slice(at));
