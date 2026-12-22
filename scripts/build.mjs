#!/usr/bin/env node
// Builds <category>/<egg>/egg.<variant>.json, one per entry in src/variants.jsonc:
// { "<variant>": { uuid, name, description, variables?: { ENV: default } } }, on top of
// src/base.jsonc, with src/install.sh as the install script. A line `@@include <file>@@` in
// install.sh is replaced by src/<file>. --check fails if a built egg is stale.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { eggFolders } from './eggs.mjs';

const check = process.argv.includes('--check');
let stale = 0;

for (const dir of eggFolders()) {
  const read = (file) => readFileSync(join(dir, 'src', file), 'utf8');
  const install = read('install.sh').replace(/^@@include (\S+)@@$/gm, (_, file) => read(file).trimEnd());

  for (const [variant, { variables = {}, ...identity }] of Object.entries(JSON.parse(read('variants.jsonc')))) {
    const egg = { ...identity, ...JSON.parse(read('base.jsonc')) };
    egg.scripts.installation.content = install;
    for (const [env, value] of Object.entries(variables)) {
      const variable = egg.variables.find((v) => v.env_variable === env);
      if (!variable) throw new Error(`${dir}: ${variant} sets ${env}, which src/base.jsonc doesn't have`);
      variable.default_value = value;
    }

    const out = join(dir, `egg.${variant}.json`);
    const json = JSON.stringify(egg, null, 2) + '\n';
    if (!check) {
      writeFileSync(out, json);
      console.log(`built ${out}`);
    } else if (!existsSync(out) || readFileSync(out, 'utf8') !== json) {
      console.error(`${out} is out of date: run node scripts/build.mjs`);
      stale++;
    }
  }
}
process.exit(stale ? 1 : 0);
