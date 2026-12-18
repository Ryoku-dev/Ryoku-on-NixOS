const paintingLeft = 508 / 2560;
const paintingBox = ([x1, y1, x2, y2]) => [
  paintingLeft + (1 - paintingLeft) * x1, y1,
  paintingLeft + (1 - paintingLeft) * x2, y2
];

export const hotspots = [
  {
    name: 'aethctl', role: 'Creator & lead developer',
    object: 'The lecturer',
    quote: 'Every new world begins with a question no one has answered.',
    note: 'The creator and lead developer of Ryoku on NixOS.',
    url: 'https://github.com/aethctl',
    box: [.394,.012,.703,.488], near: .30
  },
  {
    name: 'feelyourwarmth', role: 'Lead maintainer',
    object: 'The scribe',
    quote: 'What is worth discovering is worth preserving.',
    note: 'Keeping the NixOS port stable and moving forward.',
    url: 'https://github.com/feelyourwarmth',
    box: [.038,.08,.326,.493], near: .38
  },
  {
    name: 'The testers', role: 'Quality and feedback',
    object: 'The observers',
    quote: 'A sound idea must withstand more than the eyes of its maker.',
    note: 'The people who test, question and refine each new build.',
    url: 'https://github.com/Ryoku-dev/Ryoku-on-NixOS/issues',
    box: [.715,.267,.996,.80], near: .40
  },
  {
    name: 'NixOS', role: 'The foundation',
    object: 'The Nix Snowflake',
    quote: 'From the same design, the same world may be built anew.',
    note: 'Declarative configuration and reproducible system generations.',
    url: 'https://nixos.org/',
    box: [.868,.105,.959,.262], near: .12, emblem: true
  },
  {
    name: 'Upstream Ryoku', role: 'The original vision',
    object: 'The golden mechanism',
    quote: 'What turns before us began with another hand.',
    note: 'The upstream Ryoku project and the people who bring Hyperion to life.',
    url: 'https://ryoku.dev/',
    box: [.574,.337,.725,.607], near: .30
  },
  {
    name: 'Configuration', role: 'The measure',
    object: 'The celestial rings',
    quote: 'No orbit is free without a law to guide it.',
    note: 'The native Nix flake and your own system configuration.',
    url: 'install.html',
    box: [.267,.339,.433,.568], near: .37
  },
  {
    name: 'Reproducibility', role: 'The model',
    object: 'The orrery base',
    quote: 'Let the same constellation rise whenever the mechanism is set in motion.',
    note: 'A declarative foundation that can be revised and rebuilt.',
    url: 'install.html#update',
    box: [.188,.734,.767,.878], near: .52
  },
  {
    name: 'Documentation', role: 'Shared knowledge',
    object: 'The books',
    quote: 'What one discovers, the next need not learn alone.',
    note: 'The guides and knowledge shared by the NixOS community.',
    url: 'https://github.com/Ryoku-dev/NixOS-Documentation',
    box: [.723,.145,.835,.313], near: .12
  },
  {
    name: 'The community', role: 'The common light',
    object: 'The curious minds',
    quote: 'One light, many eyes, and a world still to be understood.',
    note: 'Everyone who contributes, shares a desktop or helps another user.',
    url: 'https://discord.gg/8KjBmUEyKA',
    box: [.333,.481,.522,.726], near: .49
  }
].map(item => item.emblem ? item : { ...item, box: paintingBox(item.box) });
