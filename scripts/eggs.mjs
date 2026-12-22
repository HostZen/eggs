// The layout every egg follows: <category>/<egg>/ (see README.md).
import { existsSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

export const CATEGORIES = ['games'];

const folders = (dir) =>
  readdirSync(dir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => join(dir, entry.name));

export const eggFolders = () => CATEGORIES.filter((category) => existsSync(category)).flatMap(folders);
