import { defineConfig } from 'vitepress';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const commandsRoot = path.resolve(__dirname, '../commands');

function groupItems(group: string) {
  const dir = path.join(commandsRoot, group);
  if (!fs.existsSync(dir)) return [];
  return fs
    .readdirSync(dir)
    .filter((f) => f.endsWith('.md'))
    .map((f) => {
      const slug = f.replace(/\.md$/, '');
      const raw = fs.readFileSync(path.join(dir, f), 'utf8');
      const m = raw.match(/^order:\s*(\d+)/m);
      const order = m ? Number(m[1]) : 999;
      return { text: `gx ${slug}`, link: `/commands/${group}/${slug}`, order };
    })
    .sort((a, b) => a.order - b.order || a.text.localeCompare(b.text))
    .map(({ text, link }) => ({ text, link }));
}

const base = process.env.GITHUB_PAGES === 'true' ? '/gx/' : '/';

export default defineConfig({
  base,
  title: 'Git Executor (GX)',
  description: 'Personal Git quality-of-life CLI for PowerShell 7.3+ with TUI panels, secrets guard, Conventional Commits, hosted issues, and release automation.',
  head: [['link', { rel: 'icon', type: 'image/svg+xml', href: `${base}gx.svg` }]],
  themeConfig: {
    logo: '/gx.svg',
    footer: {
      message: 'Released under the MIT License.',
      copyright: 'Copyright © 2026 Garvey K. Snow',
    },
    search: {
      provider: 'local',
    },
    nav: [
      { text: 'Getting Started', link: '/getting-started' },
      { text: 'Workflows & Scripting', link: '/workflows' },
      { text: 'Configuration', link: '/configuration' },
      { text: 'Commands', link: '/commands/everyday/status' },
    ],
    sidebar: [
      {
        text: 'Start Here',
        items: [
          { text: 'Getting Started', link: '/getting-started' },
          { text: 'Workflows & Scripting', link: '/workflows' },
          { text: 'Configuration & TUI', link: '/configuration' },
        ],
      },
      {
        text: 'Everyday Commands',
        collapsed: false,
        items: groupItems('everyday'),
      },
      {
        text: 'Repo Setup & Releases',
        collapsed: false,
        items: groupItems('repo'),
      },
      {
        text: 'Diagnose & SemVer',
        collapsed: false,
        items: groupItems('diagnose'),
      },
    ],
    socialLinks: [
      { icon: 'github', link: 'https://github.com/sgkens/gx' },
    ],
  },
});
