const paintingBox = ([x1, y1, x2, y2]) => [
  x1, Math.max(0, (1841 * y1 - 130) / 1440),
  x2, Math.min(1, (1841 * y2 - 130) / 1440)
];

export const hotspots = [
  {
    name: 'aethctl', role: 'Creator & lead developer',
    object: 'The astronomer',
    quote: 'The familiar sky is not the limit of what can be imagined.',
    note: 'The creator and lead developer of Ryoku on NixOS.',
    url: 'https://github.com/aethctl',
    box: [.408,.213,.647,.599], near: .47
  },
  {
    name: 'feelyourwarmth', role: 'Lead maintainer',
    object: 'The compass',
    quote: 'Even a new world must be held to a steady measure.',
    note: 'Keeping the NixOS port stable and moving forward.',
    url: 'https://github.com/feelyourwarmth',
    box: [.671,.406,.774,.574], near: .47
  },
  {
    name: 'The testers', role: 'Quality and feedback',
    object: 'The measuring instrument',
    quote: 'Look again, measure again, and let the result speak.',
    note: 'The people who test, question and refine each new build.',
    url: 'https://github.com/Ryoku-dev/Ryoku-on-NixOS/issues',
    box: [.637,.125,.82,.346], near: .36
  },
  {
    name: 'NixOS', role: 'The foundation',
    object: 'The celestial diagram',
    quote: 'Order the heavens once, and their course can be understood again.',
    note: 'Declarative configuration and reproducible system generations.',
    url: 'https://nixos.org/',
    box: [.269,.534,.432,.79], near: .51, logo: true
  },
  {
    name: 'Upstream Ryoku', role: 'The original vision',
    object: 'The night sky',
    quote: 'Every discovery begins in the light of those that came before.',
    note: 'The upstream Ryoku project and the people who bring Hyperion to life.',
    url: 'https://ryoku.dev/',
    box: [.304,.091,.595,.205], near: .03
  },
  {
    name: 'Configuration', role: 'The measure',
    object: 'The raised hand',
    quote: 'The world is not fixed by the first design we give it.',
    note: 'The native Nix flake and your own system configuration.',
    url: 'install.html',
    box: [.313,.315,.396,.436], near: .47
  },
  {
    name: 'Reproducibility', role: 'The model',
    object: 'The plans',
    quote: 'A discovery kept on paper can be made again by another hand.',
    note: 'A declarative foundation that can be revised and rebuilt.',
    url: 'install.html#update',
    box: [.625,.756,.784,.842], near: .55
  },
  {
    name: 'Documentation', role: 'Shared knowledge',
    object: 'The open book',
    quote: 'What one discovers, the next need not learn alone.',
    note: 'The guides and knowledge shared by the NixOS community.',
    url: 'https://github.com/Ryoku-dev/NixOS-Documentation',
    box: [.719,.574,.868,.696], near: .52
  },
  {
    name: 'The community', role: 'The common light',
    object: 'The cathedral',
    quote: 'The tallest spire is raised by many hands.',
    note: 'Everyone who contributes, shares a desktop or helps another user.',
    url: 'https://discord.gg/8KjBmUEyKA',
    box: [.037,.074,.277,.396], near: .125
  }
].map(item => ({ ...item, box: paintingBox(item.box) }));
