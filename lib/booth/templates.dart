import 'arrange.dart';
import 'layouts.dart';
import 'page_doc.dart';

/// A tall page to begin with: its ground, its windows and its words. All of it can be changed.
class Template {
  const Template(this.name, this.ground, this.cells, {this.words = const [], this.stickers = const []});
  final String name;
  final Part ground;
  final List<Part> cells;
  final List<Part> words;
  final List<Part> stickers;
}

const _paper = {'edge': '#fbfaf6', 'rim': 0.028, 'foot': 0.09, 'shadow': 0.8};

const templates = <Template>[
  Template(
    'Post card',
    {'colour': '#f3ead6'},
    [
      {
        'at': [0.09, 0.1, 0.82, 0.58],
        ..._paper,
        'turn': -2.0,
        'tape': true,
      },
    ],
    words: [
      {
        'text': 'Hello from here',
        'font': 'hand',
        'at': [0.5, 0.79],
        'size': 0.115,
        'turn': -2.0,
        'ink': '#1c2236',
      },
      {
        'text': 'date',
        'font': 'plain',
        'at': [0.5, 0.875],
        'size': 0.036,
        'ink': '#7a6f5e',
      },
    ],
  ),
  Template(
    'Window',
    {'colour': '#17161a', 'blur': 0},
    [
      {
        'at': [0.1, 0.2, 0.8, 0.6],
        'round': 0.06,
        'shadow': 0.9,
      },
    ],
    words: [
      {
        'text': 'Today',
        'font': 'bold',
        'at': [0.5, 0.115],
        'size': 0.15,
        'ink': '#f7f4ec',
      },
    ],
  ),
  Template(
    'Headline',
    {'colour': '#e2684a'},
    [
      {
        'at': [0, 0.36, 1, 0.64],
      },
    ],
    words: [
      {
        'text': 'A good\nday',
        'font': 'bold',
        'at': [0.07, 0.185],
        'size': 0.24,
        'align': 'left',
        'ink': '#f7f4ec',
      },
    ],
  ),
  Template(
    'Arch',
    {'colour': '#f3ead6', 'to': '#e9c9b1'},
    [
      {
        'at': [0.14, 0.13, 0.72, 0.62],
        'shape': 'arch',
      },
    ],
    words: [
      {
        'text': 'Slow morning',
        'font': 'hand',
        'at': [0.5, 0.835],
        'size': 0.13,
        'ink': '#7b3f26',
      },
    ],
  ),
  Template(
    'Two prints',
    {'colour': '#8fa6b8'},
    [
      {
        'at': [0.08, 0.08, 0.62, 0.4],
        ..._paper,
        'turn': -5.0,
      },
      {
        'at': [0.31, 0.46, 0.62, 0.4],
        ..._paper,
        'turn': 4.0,
      },
    ],
    words: [
      {
        'text': 'you and me',
        'font': 'hand',
        'at': [0.36, 0.915],
        'size': 0.12,
        'ink': '#f7f4ec',
        'turn': -2.0,
      },
    ],
  ),
  Template(
    'Then and now',
    {'colour': '#f6f5f1'},
    [
      {
        'at': [0.06, 0.04, 0.88, 0.42],
        'round': 0.03,
      },
      {
        'at': [0.06, 0.48, 0.88, 0.42],
        'round': 0.03,
      },
    ],
    words: [
      {
        'text': 'then',
        'font': 'bold',
        'at': [0.11, 0.425],
        'size': 0.075,
        'align': 'left',
        'ink': '#f7f4ec',
      },
      {
        'text': 'now',
        'font': 'bold',
        'at': [0.11, 0.865],
        'size': 0.075,
        'align': 'left',
        'ink': '#f7f4ec',
      },
    ],
  ),
  Template(
    'Magazine',
    {'colour': '#f6f5f1'},
    [
      {
        'at': [0.07, 0.2, 0.86, 0.42],
      },
      {
        'at': [0.07, 0.64, 0.42, 0.24],
      },
      {
        'at': [0.51, 0.64, 0.42, 0.24],
      },
    ],
    words: [
      {
        'text': 'Weekend',
        'font': 'bold',
        'at': [0.06, 0.1],
        'size': 0.2,
        'align': 'left',
        'ink': '#17161a',
      },
      {
        'text': 'date',
        'font': 'plain',
        'at': [0.07, 0.165],
        'size': 0.036,
        'align': 'left',
        'ink': '#6a6863',
      },
      {
        'text': 'Three pictures and no plan',
        'font': 'plain',
        'at': [0.07, 0.925],
        'size': 0.036,
        'align': 'left',
        'ink': '#6a6863',
      },
    ],
  ),
  Template(
    'Balloons',
    {'colour': '#ffd9e2', 'pattern': 'dots', 'second': '#ffffff'},
    [
      {
        'at': [0.06, 0.06, 0.62, 0.34875],
        'shape': 'oval',
        'edge': '#ffffff',
        'rim': 0.018,
      },
      {
        'at': [0.44, 0.36, 0.5, 0.28125],
        'shape': 'oval',
        'edge': '#ffffff',
        'rim': 0.018,
      },
      {
        'at': [0.08, 0.57, 0.46, 0.25875],
        'shape': 'oval',
        'edge': '#ffffff',
        'rim': 0.018,
      },
    ],
    words: [
      {
        'text': 'Happy birthday',
        'font': 'hand',
        'at': [0.5, 0.905],
        'size': 0.15,
        'ink': '#c8322c',
        'turn': -3.0,
      },
    ],
  ),
  Template(
    'Film',
    {'colour': '#17161a', 'paper': 0.2},
    [
      {
        'at': [0.12, 0.05, 0.76, 0.285],
      },
      {
        'at': [0.12, 0.3525, 0.76, 0.285],
      },
      {
        'at': [0.12, 0.655, 0.76, 0.285],
      },
    ],
    words: [
      {
        'text': '24',
        'font': 'plain',
        'at': [0.06, 0.0675],
        'size': 0.045,
        'ink': '#f6c445',
      },
      {
        'text': '25',
        'font': 'plain',
        'at': [0.06, 0.37],
        'size': 0.045,
        'ink': '#f6c445',
      },
      {
        'text': '26',
        'font': 'plain',
        'at': [0.06, 0.6725],
        'size': 0.045,
        'ink': '#f6c445',
      },
    ],
  ),
  Template(
    'Diary',
    {'colour': '#d8d4cc', 'pattern': 'checks', 'second': '#cfcac0'},
    [
      {
        'at': [0.07, 0.05, 0.52, 0.31],
        ..._paper,
        'turn': -4.0,
        'tape': true,
      },
      {
        'at': [0.42, 0.33, 0.52, 0.31],
        ..._paper,
        'turn': 3.0,
        'tape': true,
      },
      {
        'at': [0.07, 0.6, 0.52, 0.31],
        ..._paper,
        'turn': -2.0,
        'tape': true,
      },
    ],
    words: [
      {
        'text': 'first\nthis',
        'font': 'hand',
        'at': [0.78, 0.19],
        'size': 0.115,
        'ink': '#1c2236',
        'turn': 3.0,
      },
      {
        'text': 'then\nthat',
        'font': 'hand',
        'at': [0.22, 0.485],
        'size': 0.115,
        'ink': '#1c2236',
        'turn': -4.0,
      },
      {
        'text': 'and\nhome',
        'font': 'hand',
        'at': [0.78, 0.76],
        'size': 0.115,
        'ink': '#1c2236',
        'turn': 2.0,
      },
    ],
  ),
  Template(
    'Four of a day',
    {'colour': '#54695c'},
    [
      {
        'at': [0.06, 0.16, 0.43, 0.36],
        'round': 0.02,
      },
      {
        'at': [0.51, 0.16, 0.43, 0.26],
        'round': 0.02,
      },
      {
        'at': [0.06, 0.535, 0.43, 0.26],
        'round': 0.02,
      },
      {
        'at': [0.51, 0.435, 0.43, 0.36],
        'round': 0.02,
      },
    ],
    words: [
      {
        'text': 'Out there',
        'font': 'bold',
        'at': [0.06, 0.095],
        'size': 0.15,
        'align': 'left',
        'ink': '#f3ead6',
      },
      {
        'text': 'date',
        'font': 'plain',
        'at': [0.06, 0.835],
        'size': 0.036,
        'align': 'left',
        'ink': '#d8d4cc',
      },
    ],
  ),
  Template(
    'Big heart',
    {'colour': '#c8322c'},
    [
      {
        'at': [0.08, 0.25, 0.84, 0.4579],
        'shape': 'heart',
      },
    ],
    words: [
      {
        'text': 'always',
        'font': 'hand',
        'at': [0.5, 0.82],
        'size': 0.2,
        'ink': '#f7f4ec',
        'turn': -4.0,
      },
    ],
  ),
];

/// Puts a template on a page. Its photos stay, and so do words that a person wrote and what was drawn.
PageDoc templated(PageDoc d, Template t, {required String date}) {
  final own = [
    for (final w in d.words)
      if (w['of'] != 'template') w,
  ];
  final photos = [
    for (final c in d.cells)
      if (hasPhoto(c)) photoOf(c),
    ...d.aside,
  ];
  final cells = [
    for (final (i, c) in t.cells.indexed) {...c, if (i < photos.length) ...photos[i]},
  ];
  return d
      .with_('ground', t.ground)
      .with_('cells', cells)
      .with_('words', [
        for (final w in t.words) {...w, 'of': 'template', if (w['text'] == 'date') 'text': date},
        ...own,
      ])
      .make('aside', photos.length > t.cells.length ? photos.sublist(t.cells.length) : null)
      .make('template', t.name);
}

/// The first page of each kind, with these photos in it.
PageDoc freshPage(PageKind kind, List<Part> photos, {required int seed, required String date, Part made = const {}}) {
  final base = PageDoc({
    'version': 1,
    'ratio': 0.8,
    'seed': seed,
    'ground': const <String, Object?>{'colour': '#f6f5f1'},
    'cells': const <Part>[],
    'made': {'kind': kind.name, 'wide': 2400, ...made},
  });
  switch (kind) {
    case PageKind.collage:
      return arranged(
        base
            .make('layout', layoutsFor(photos.isEmpty ? 4 : photos.length).first.id)
            .make('gap', 0.02)
            .make('rim', 0.03)
            .make('aside', photos),
      );
    case PageKind.contact:
      return arranged(
        base
            .with_('words', [
              {'text': date, 'font': 'hand', 'size': 0.055, 'align': 'left', 'ink': '#c8322c', 'head': true},
            ])
            .make('aside', photos)
            .make('wide', 3200),
      );
    case PageKind.strip:
      return arranged(
        base
            .with_('words', [
              {'text': date, 'font': 'hand', 'size': 0.1, 'ink': inkOn('#f6f5f1'), 'foot': true},
            ])
            .make('aside', photos),
      );
    case PageKind.story:
      final t = templates.firstWhere((t) => t.cells.length >= photos.length.clamp(1, 4), orElse: () => templates.first);
      return templated(base.with_('ratio', 0.5625).make('aside', photos).make('wide', 1440), t, date: date);
  }
}
