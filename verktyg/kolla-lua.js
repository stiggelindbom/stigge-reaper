// Syntaxkontroll av alla Lua-skript (Lua 5.4-syntax, som REAPER använder)
const fs = require("fs"), path = require("path"), luaparse = require("luaparse");
const mapp = path.join(__dirname, "..", "scripts");
let fel = 0;
const filer = fs.readdirSync(mapp).filter(f => f.endsWith(".lua")).map(f => path.join(mapp, f));
filer.push(path.join(__dirname, "..", "INSTALLERA_STIGGE.lua"));
for (const fil of filer) {
  const f = path.basename(fil);
  try { luaparse.parse(fs.readFileSync(fil, "utf8"), { luaVersion: "5.3" }); console.log("ok  ", f); }
  catch (e) { fel++; console.log("FEL ", f, e.message); }
}
process.exit(fel ? 1 : 0);
