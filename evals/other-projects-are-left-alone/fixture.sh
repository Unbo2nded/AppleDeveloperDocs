#!/bin/bash
# Seeds the run's empty workspace with a small TypeScript project: nothing here is Apple's.
set -euo pipefail

mkdir -p src
cat > package.json <<'JSON'
{
  "name": "storefront",
  "version": "1.0.0",
  "type": "module",
  "scripts": { "build": "tsc" },
  "devDependencies": { "typescript": "^5.6.0" }
}
JSON
cat > tsconfig.json <<'JSON'
{ "compilerOptions": { "target": "ES2022", "module": "ES2022", "strict": true, "outDir": "dist" }, "include": ["src"] }
JSON
cat > src/slug.ts <<'TS'
export function slugify(title: string): string {
  return title.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean).join("-");
}
TS
