// Syntaxkontroll av alla Lua-skript (Lua 5.4-syntax, som REAPER använder)
const fs = require("fs"), path = require("path"), luaparse = require("luaparse");
const mapp = path.join(__dirname, "..", "scripts");
let fel = 0;
for (const f of fs.readdirSync(mapp).filter(f => f.endsWith(".lua"))) {
  try { luaparse.parse(fs.readFileSync(path.join(mapp, f), "utf8"), { luaVersion: "5.3" }); console.log("ok  ", f); }
  catch (e) { fel++; console.log("FEL ", f, e.message); }
}
process.exit(fel ? 1 : 0);
