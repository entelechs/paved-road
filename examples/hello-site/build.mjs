// The smallest site build: copy src/ to dist/. A real site runs its framework here (Astro, Vite, Next.js export, ...).
import { cpSync, rmSync } from 'node:fs';
rmSync('dist', { recursive: true, force: true });
cpSync('src', 'dist', { recursive: true });
console.log('built dist/');
