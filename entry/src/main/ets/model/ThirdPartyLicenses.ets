export interface ThirdPartyLicense {
  id: string;
  name: string;
  license: string;
  copyright: string;
  resource: string;
}

// Keep notices verbatim from the distributed components; development-only tools are not shipped.
export const THIRD_PARTY_LICENSES: ThirdPartyLicense[] = [
  {
    id: 'uv', name: 'uv', license: 'MIT',
    copyright: 'Copyright (c) 2025 Astral Software Inc.', resource: 'licenses/uv.txt'
  },
  {
    id: 'xterm', name: 'xterm.js · 5.5.0', license: 'MIT',
    copyright: 'The xterm.js authors, SourceLair Private Company, and Christopher Jeffrey',
    resource: 'linux-console/LICENSE.txt'
  },
  {
    id: 'xterm-fit', name: 'xterm.js Fit Addon · 0.10.0', license: 'MIT',
    copyright: 'Copyright (c) 2019, The xterm.js authors',
    resource: 'linux-console/FIT-LICENSE.txt'
  },
  {
    id: 'reactbits', name: 'ReactBits · Shiny Text / Spotlight Card / Animated Content', license: 'MIT + Commons Clause',
    copyright: 'Copyright (c) 2026 David Haz', resource: 'licenses/reactbits.txt'
  },
  {
    id: 'mathjax', name: 'MathJax · 3.2.2', license: 'Apache-2.0',
    copyright: 'Copyright (c) 2009-2022 The MathJax Consortium', resource: 'math/LICENSE.txt'
  },
  {
    id: 'mermaid', name: 'Mermaid · 12.3.0', license: 'MIT',
    copyright: 'Copyright (c) 2014 - 2022 Knut Sveidqvist', resource: 'licenses/mermaid.txt'
  },
  {
    id: 'quickjs', name: 'QuickJS · 2026-06-04', license: 'MIT',
    copyright: 'Copyright (c) 2017-2021 Fabrice Bellard\nCopyright (c) 2017-2021 Charlie Gordon',
    resource: 'licenses/quickjs.txt'
  },
  {
    id: 'bencho', name: 'Bencho Liquid Toggle', license: 'MIT',
    copyright: 'Copyright (c) 2026 Lorenzo Cabra', resource: 'licenses/bencho.txt'
  },
  {
    id: 'three', name: 'Three.js / OrbitControls · 0.186.1', license: 'MIT',
    copyright: 'Copyright © 2010-2026 three.js authors', resource: 'interactive-web/THREE-LICENSE.txt'
  },
  {
    id: 'office-bundle', name: 'fflate / xmldom / PptxGenJS / Lucide', license: 'MIT / ISC',
    copyright: 'Arjun Barrett, xmldom contributors, Brent Ely, Lucide Icons and Contributors, and Cole Bemis', resource: 'licenses/office-bundle.txt'
  },
  {
    id: 'lieflat-charts', name: 'Lieflat Charts', license: 'PolyForm Noncommercial License 1.0.0',
    copyright: 'lieflat (@larashero3-dotcom)', resource: 'licenses/lieflat-charts.txt'
  },
  {
    id: 'models-dev', name: 'Models.dev', license: 'MIT',
    copyright: 'Copyright (c) 2025 models.dev', resource: 'licenses/models-dev.txt'
  },
  {
    id: 'chartjs', name: 'Chart.js · 4.5.1', license: 'MIT',
    copyright: 'Chart.js contributors and Jukka Kurkela', resource: 'licenses/chartjs.txt'
  },
  {
    id: 'echarts', name: 'Apache ECharts · 6.0.0', license: 'Apache-2.0 and bundled dependency notices',
    copyright: 'Copyright 2017-2025 The Apache Software Foundation', resource: 'licenses/echarts.txt'
  },
  {
    id: 'inter', name: 'Inter · Latin variable font', license: 'SIL Open Font License 1.1',
    copyright: 'The Inter Project Authors', resource: 'licenses/inter.txt'
  },
  {
    id: 'cormorant', name: 'Cormorant Garamond · Editorial Latin subset', license: 'SIL Open Font License 1.1',
    copyright: 'Copyright 2015 the Cormorant Project Authors', resource: 'licenses/cormorant.txt'
  },
  {
    id: 'wenkai-lite', name: 'LXGW WenKai Lite · Editorial Han subset', license: 'SIL Open Font License 1.1',
    copyright: 'Copyright 2021-2026 LXGW\nCopyright 2020 The Klee Project Authors', resource: 'licenses/wenkai-lite.txt'
  },
  {
    id: 'sensitive-lexicon', name: 'Sensitive-lexicon', license: 'MIT (upstream repository)',
    copyright: 'Copyright (c) 2024~2099 Konsheng', resource: 'moderation/SENSITIVE-LEXICON-LICENSE.txt'
  },
  {
    id: 'huawei-samples', name: 'Huawei Ability samples', license: 'Apache-2.0',
    copyright: 'Copyright (c) 2026 Huawei Device Co., Ltd.', resource: 'licenses/huawei-samples.txt'
  }
];
