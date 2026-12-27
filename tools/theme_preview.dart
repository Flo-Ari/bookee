import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bookee/database_preview.dart';
import 'package:bookee/domain/market_holdings.dart';
import 'package:bookee/infrastructure/cloud.dart';
import 'package:bookee/infrastructure/entry_audio.dart';
import 'package:bookee/infrastructure/exchange_rates.dart';
import 'package:bookee/infrastructure/market_prices.dart';
import 'package:bookee/main.dart';
import 'package:flutter/material.dart';

const _iconBackground = String.fromEnvironment('BOOKEE_ICON_BACKGROUND');
const _iconPath = String.fromEnvironment('BOOKEE_ICON_PATH');
final _hexPattern = RegExp(r'^#?[0-9a-fA-F]{6}$');

Color? _parseHex(String input) {
  final value = input.trim();
  if (!_hexPattern.hasMatch(value)) return null;
  return Color(0xFF000000 | int.parse(value.replaceFirst('#', ''), radix: 16));
}

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final icon = _parseHex(_iconBackground);
  if (icon == null || _iconPath.isEmpty) {
    throw StateError('Start this preview with python3 tools/preview_theme.py.');
  }
  final light = LedgerDatabase();
  final dark = LedgerDatabase();
  await light.open();
  await dark.open();
  await light.setPreference('theme', ThemeMode.light.name);
  await dark.setPreference('theme', ThemeMode.dark.name);
  runApp(
    MaterialApp(
      title: '小书账本预览',
      debugShowCheckedModeBanner: false,
      home: _ThemePreview(light: light, dark: dark, icon: icon),
    ),
  );
}

class _ThemePreview extends StatefulWidget {
  const _ThemePreview({
    required this.light,
    required this.dark,
    required this.icon,
  });

  final LedgerDatabase light;
  final LedgerDatabase dark;
  final Color icon;

  @override
  State<_ThemePreview> createState() => _ThemePreviewState();
}

class _ThemePreviewState extends State<_ThemePreview> {
  final _audio = EntryAudio()..prepare();
  final _lightArchive = _PreviewArchive();
  final _darkArchive = _PreviewArchive();
  Color _light = bookeeTheme(Brightness.light).scaffoldBackgroundColor;
  Color _dark = bookeeTheme(Brightness.dark).scaffoldBackgroundColor;
  late Color _icon = widget.icon;
  Size _viewport = const Size(420, 740);

  ThemeData _theme(Brightness brightness) => bookeeTheme(
        brightness,
        background: brightness == Brightness.dark ? _dark : _light,
      );

  Widget _colorField(String label, Color initial, ValueChanged<Color> update) =>
      SizedBox(
        width: 180,
        child: TextFormField(
          initialValue: _hex(initial),
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: (value) =>
              _parseHex(value ?? '') == null ? '请输入六位十六进制色值' : null,
          onChanged: (value) {
            final color = _parseHex(value);
            if (color != null) setState(() => update(color));
          },
        ),
      );

  Widget _ledger(
    BuildContext context,
    String label,
    LedgerDatabase store,
    double width,
  ) {
    final size = Size(width, _viewport.height);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(size: size),
              child: LedgerApp(store,
                  themeBuilder: _theme,
                  feedback: _audio.play,
                  unlockAudio: _audio.unlock,
                  previewArchive: identical(store, widget.light)
                      ? _lightArchive
                      : _darkArchive,
                  previewMarket: _previewMarket),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF1F4FA),
        appBar: AppBar(title: const Text('小书账本预览 · 模拟数据')),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min(_viewport.width, constraints.maxWidth - 32);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _colorField('浅色背景', _light, (color) => _light = color),
                      _colorField('深色背景', _dark, (color) => _dark = color),
                      _colorField('图标背景', _icon, (color) => _icon = color),
                      Semantics(
                        image: true,
                        label: '启动图标预览',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: ColoredBox(
                            color: _icon,
                            child: Image.network(
                              Uri.base.resolve(_iconPath).toString(),
                              width: 64,
                              height: 64,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (size, label) in const [
                        (Size(360, 640), '紧凑 · 360×640'),
                        (Size(420, 740), '常规 · 420×740'),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: _viewport == size,
                          onSelected: (_) => setState(() => _viewport = size),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 16,
                    runSpacing: 24,
                    children: [
                      _ledger(context, '浅色界面', widget.light, width),
                      _ledger(context, '深色界面', widget.dark, width),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );
}

Future<MarketMark> _previewMarket(MarketSymbol symbol, String base) async {
  final price = switch (symbol) {
    MarketSymbol.btc => '50000',
    MarketSymbol.spy => '500',
    MarketSymbol.qqq => '450',
    MarketSymbol.usdt => '0.9985',
    MarketSymbol.nvda => '200',
    MarketSymbol.tsla => '410',
    MarketSymbol.spcx => '160',
  };
  final now = DateTime.now();
  return MarketPrices.value(MarketQuote(price, now, MarketSource.preview), base,
      fetchFx: (from, to) async => ExchangeQuote.fromUsd({
            'data': {
              'currency': 'USD',
              'rates': {'CNY': '7.2', 'EUR': '0.9', 'HKD': '7.8', 'JPY': '150'}
            },
          }, from, to, now));
}

class _PreviewArchive implements CloudArchive {
  final _items = <String, (BackupRecord, Uint8List)>{};
  int _revision = 0;

  @override
  Future<List<BackupRecord>> list() async => [
        for (final item in _items.values) item.$1
      ]..sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));

  @override
  Future<BackupRecord> save(Uint8List bytes, {BackupRecord? existing}) async {
    if (existing != null && _items[existing.id]?.$1.etag != existing.etag) {
      throw StateError('备份已变更，请重新打开列表');
    }
    final revision = (++_revision).toString();
    final id = existing?.id ?? 'preview-$revision';
    final record=BackupRecord(id, revision, DateTime.now());
    _items[id] = (record, Uint8List.fromList(bytes));
    return record;
  }

  @override
  Future<Uint8List> restore(BackupRecord record) async {
    final item = _items[record.id];
    if (item == null || item.$1.etag != record.etag)
      throw StateError('备份已变更，请重新打开列表');
    return Uint8List.fromList(item.$2);
  }
}
