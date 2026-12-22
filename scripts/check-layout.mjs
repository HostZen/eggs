#!/usr/bin/env node
// Fails when a file is outside the layout in README.md, or an egg's README lacks a section.
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { CATEGORIES, eggFolders } from './eggs.mjs';

const ROOT_FILES = ['.gitignore', 'LICENSE', 'README.md'];
const ROOT_FOLDERS = ['.github', 'scripts', ...CATEGORIES];
const SOURCES = ['base.jsonc', 'install.sh', 'variants.jsonc'];
const SECTIONS = ['Eggs', 'Paired extension', 'Egg features', 'Ports', 'Images', 'Variables'];

const problems = [];
const files = execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'], { encoding: 'utf8' })
  .split('\0')
  .filter((file) => file && existsSync(file));

for (const file of files) {
  const [top, egg, ...rest] = file.split('/');
  if (egg === undefined ? !ROOT_FILES.includes(top) : !ROOT_FOLDERS.includes(top)) {
    problems.push(`${file}: not part of the layout`);
  } else if (CATEGORIES.includes(top)) {
    const [name] = rest;
    if (!/^[a-z0-9-]+$/.test(egg) || !rest.length) problems.push(`${file}: eggs go in ${top}/<egg>/, in lowercase`);
    else if (rest.length === 1 && name !== 'README.md' && !/^egg\.[a-z0-9-]+\.json$/.test(name))
      problems.push(`${file}: only README.md and egg.<variant>.json go here, the rest in src/`);
    else if (rest.length > 1 && name !== 'src') problems.push(`${file}: supporting files go in ${top}/${egg}/src/`);
    // The panel reads every .json, .yml and .yaml file in the repository as a possible egg.
    else if (rest.length > 1 && /\.(json|ya?ml)$/.test(file)) problems.push(`${file}: use .jsonc, so the panel can't list it as an egg`);
  }
}

for (const dir of eggFolders()) {
  const missing = SOURCES.filter((file) => !existsSync(join(dir, 'src', file)));
  for (const file of missing) problems.push(`${dir}/src/${file}: missing`);
  if (!missing.includes('variants.jsonc')) {
    const variants = Object.keys(JSON.parse(readFileSync(join(dir, 'src/variants.jsonc'), 'utf8')));
    for (const file of files) {
      const variant = file.startsWith(`${dir}/`) && file.slice(dir.length + 1).match(/^egg\.([^/]+)\.json$/)?.[1];
      if (variant && !variants.includes(variant)) problems.push(`${file}: not in src/variants.jsonc`);
    }
  }

  const readme = join(dir, 'README.md');
  if (!existsSync(readme)) {
    problems.push(`${readme}: missing`);
    continue;
  }
  const headings = readFileSync(readme, 'utf8').match(/^## .+$/gm)?.map((heading) => heading.slice(3).trim()) ?? [];
  for (const section of SECTIONS) if (!headings.includes(section)) problems.push(`${readme}: no "## ${section}" section`);
}

for (const problem of problems) console.error(problem);
process.exit(problems.length ? 1 : 0);
