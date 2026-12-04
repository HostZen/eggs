#!/usr/bin/env node
// Inlines <egg>/install.sh into <egg>/egg.base.json -> <egg>/egg-<egg>.json. --check fails if stale.
// A line `@@include <file>@@` in install.sh is replaced by <egg>/<file>, so templates live on their own.
// <egg>/variants.json adds eggs built from the same base: { "<variant>": { uuid, name, description,
// variables: { ENV: default } } } -> <egg>/egg-<variant>.json.
import { readdirSync, readFileSync, statSync, writeFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const check = process.argv.includes('--check');
let stale = 0;

function write(out, egg) {
  const json = JSON.stringify(egg, null, 2) + '\n';
  if (check) {
    if (!existsSync(out) || readFileSync(out, 'utf8') !== json) {
      console.error(`${out} is out of date: run node scripts/build.mjs`);
      stale++;
    }
  } else {
    writeFileSync(out, json);
    console.log(`built ${out}`);
  }
}

for (const dir of readdirSync('.').filter((d) => existsSync(join(d, 'egg.base.json')) && statSync(d).isDirectory())) {
  const egg = JSON.parse(readFileSync(join(dir, 'egg.base.json'), 'utf8'));
  egg.scripts.installation.content = readFileSync(join(dir, 'install.sh'), 'utf8').replace(/^@@include (\S+)@@$/gm, (_, file) =>
    readFileSync(join(dir, file), 'utf8').trimEnd(),
  );
  write(join(dir, `egg-${dir}.json`), egg);

  const variantsFile = join(dir, 'variants.json');
  if (!existsSync(variantsFile)) continue;
  for (const [name, variant] of Object.entries(JSON.parse(readFileSync(variantsFile, 'utf8')))) {
    const copy = structuredClone(egg);
    copy.uuid = variant.uuid;
    copy.name = variant.name;
    copy.description = variant.description;
    for (const [env, value] of Object.entries(variant.variables ?? {})) {
      const variable = copy.variables.find((v) => v.env_variable === env);
      if (!variable) throw new Error(`${variantsFile}: ${name} sets ${env}, which ${dir}/egg.base.json doesn't have`);
      variable.default_value = value;
    }
    write(join(dir, `egg-${name}.json`), copy);
  }
}
process.exit(stale ? 1 : 0);
