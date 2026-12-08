import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';

export default defineConfig({
  integrations: [
    starlight({
      title: 'Git Executor (GX)',
      description: 'Personal Git quality-of-life CLI with TUI panels, Conventional Commits, hosted issues/MRs, and secrets guardrails.',
      social: [
        { icon: 'github', label: 'GitHub', href: 'https://github.com/sgkens/gx' },
      ],
      sidebar: [
        {
          label: 'Start Here',
          items: [
            { label: 'Overview', slug: 'index' },
            { label: 'Getting Started', slug: 'getting-started' },
            { label: 'Configuration & TUI', slug: 'configuration' },
          ],
        },
        {
          label: 'Everyday Commands',
          autogenerate: { directory: 'commands/everyday' },
        },
        {
          label: 'Repo Setup & Releases',
          autogenerate: { directory: 'commands/repo' },
        },
        {
          label: 'Diagnose & SemVer',
          autogenerate: { directory: 'commands/diagnose' },
        },
      ],
    }),
  ],
});
