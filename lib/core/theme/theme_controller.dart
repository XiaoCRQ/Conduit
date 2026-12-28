import 'dart:io';

import 'package:conduit/core/theme/app_palette.dart';
import 'package:conduit/core/theme/custom_font_file.dart';
import 'package:conduit/core/theme/terminal_appearance.dart';
import 'package:conduit/core/theme/theme_preferences_repository.dart';
import 'package:conduit/features/snippets/domain/terminal_snippet.dart';
import 'package:conduit_vt/conduit_vt.dart' show TerminalStyle;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<void> _registerFont(String family, Uint8List bytes) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

class ThemeController extends ChangeNotifier {
  ThemeController(
    this._repository, {
    Future<Directory> Function() fontDirectory = getApplicationSupportDirectory,
    Future<void> Function(String, Uint8List) loadFont = _registerFont,
  }) : _fontDirectory = fontDirectory,
       _loadFont = loadFont;

  final Future<Directory> Function() _fontDirectory;
  final Future<void> Function(String, Uint8List) _loadFont;
  final _loadedFonts = <String>{};
  CustomFont? _customFont;

  final ThemePreferencesRepository _repository;

  ThemeMode _themeMode = ThemeMode.dark;
  AppPalette _palette = AppPalette.synthwave;
  TerminalFontOption _terminalFont = TerminalFontOption.atkynsonNerdFont;
  double _terminalFontSize = terminalFontSizeDefault;
  List<TerminalKeyboardRow> _terminalKeyboardRows = defaultTerminalKeyboardRows;
  List<TerminalSnippet> _terminalSnippets = const [];
  bool _showLocalShell = true;
  bool _terminalMouseInput = false;
  bool _closeTabOnExit = false;
  bool _composeVoiceButton = true;
  TerminalEnterSequence _terminalEnterSequence = TerminalEnterSequence.cr;

  ThemeMode get themeMode => _themeMode;
  AppPalette get palette => _palette;
  TerminalFontOption get terminalFont => _terminalFont;
  String? get customFontName => _customFont?.name;
  String get terminalFontFamily => _terminalFont == TerminalFontOption.custom
      ? 'Conduit_${_customFont!.hash}'
      : _terminalFont.fontFamily;
  static final _customFallback = [
    TerminalFontOption.atkynsonNerdFont.fontFamily,
    ...const TerminalStyle().fontFamilyFallback,
  ];
  List<String> get terminalFontFallback =>
      _terminalFont == TerminalFontOption.custom
      ? _customFallback
      : const TerminalStyle().fontFamilyFallback;
  double get terminalFontSize => _terminalFontSize;
  List<TerminalKeyboardRow> get terminalKeyboardRows =>
      List.unmodifiable(_terminalKeyboardRows);
  List<TerminalSnippet> get terminalSnippets =>
      List.unmodifiable(_terminalSnippets);
  bool get showLocalShell => _showLocalShell;
  bool get terminalMouseInput => _terminalMouseInput;
  bool get closeTabOnExit => _closeTabOnExit;
  bool get composeVoiceButton => _composeVoiceButton;
  TerminalEnterSequence get terminalEnterSequence => _terminalEnterSequence;

  Future<void> load() async {
    final preferences = await _repository.load();
    _themeMode = preferences.themeMode;
    _palette = preferences.palette;
    _customFont = preferences.customFont;
    _terminalFont = await _resolveFont(preferences.terminalFont);
    _terminalFontSize = preferences.terminalFontSize;
    _terminalKeyboardRows = List.of(preferences.terminalKeyboardRows);
    _terminalSnippets = List.of(preferences.terminalSnippets);
    _showLocalShell = preferences.showLocalShell;
    _terminalMouseInput = preferences.terminalMouseInput;
    _closeTabOnExit = preferences.closeTabOnExit;
    _composeVoiceButton = preferences.composeVoiceButton;
    _terminalEnterSequence = preferences.terminalEnterSequence;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) {
      return;
    }
    _themeMode = mode;
    notifyListeners();
    await _save();
  }

  Future<void> setPalette(AppPalette palette) async {
    if (_palette == palette) {
      return;
    }
    _palette = palette;
    notifyListeners();
    await _save();
  }

  Future<File> _fontFile(String hash) async {
    final directory = await _fontDirectory();
    return File(p.join(directory.path, 'terminal-$hash.font'));
  }

  Future<void> _register(String hash, Uint8List bytes) async {
    if (_loadedFonts.contains(hash)) return;
    await _loadFont('Conduit_$hash', bytes);
    _loadedFonts.add(hash);
  }

  Future<TerminalFontOption> _resolveFont(TerminalFontOption option) async {
    if (option != TerminalFontOption.custom) return option;
    final font = _customFont;
    if (font == null) return TerminalFontOption.atkynsonNerdFont;
    try {
      final file = await _fontFile(font.hash);
      if (!_loadedFonts.contains(font.hash)) {
        final data = await compute(readCustomFont, file.path);
        if (data.hash != font.hash) throw const FormatException('Font changed');
        await _register(data.hash, data.bytes);
      }
      return option;
    } on Exception {
      _customFont = null;
      return TerminalFontOption.atkynsonNerdFont;
    }
  }

  Future<void> setTerminalFont(TerminalFontOption font) async {
    if (_terminalFont == font) return;
    final resolved = await _resolveFont(font);
    await _save(font: resolved, custom: _customFont);
  }

  Future<void> importCustomFont(String path, String name) async {
    if (!const {'.ttf', '.otf'}.contains(p.extension(name).toLowerCase())) {
      throw const FormatException('Expected TTF or OTF');
    }
    final data = await compute(readCustomFont, path);
    final file = await _fontFile(data.hash);
    await _register(data.hash, data.bytes);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(data.bytes, flush: true);
    await temp.rename(file.path);
    await _replaceCustomFont((hash: data.hash, name: p.basename(name)));
  }

  Future<void> removeCustomFont() => _replaceCustomFont(null);

  Future<void> _replaceCustomFont(CustomFont? next) async {
    final previous = _customFont;
    final option = next == null
        ? TerminalFontOption.atkynsonNerdFont
        : TerminalFontOption.custom;
    await _save(font: option, custom: next);

    if (previous != null && previous.hash != next?.hash) {
      try {
        await (await _fontFile(previous.hash)).delete();
      } on FileSystemException {
        // The new selection is already saved; cleanup is best effort.
      }
    }
  }

  Future<void> setTerminalFontSize(double size) async {
    final normalized = normalizeTerminalFontSize(size);
    if (_terminalFontSize == normalized) {
      return;
    }
    _terminalFontSize = normalized;
    notifyListeners();
    await _save();
  }

  Future<void> setTerminalKeyboardRows(List<TerminalKeyboardRow> rows) async {
    final normalized = <TerminalKeyboardRow>[];
    for (final row in rows) {
      final seen = <TerminalKeyboardAction>{};
      final items = <TerminalKeyboardItem>[];
      for (final item in row.items) {
        final action = item.action;
        if (item.kind == TerminalKeyboardItemKind.builtIn && action != null) {
          if (seen.add(action)) {
            items.add(item);
          }
        } else {
          items.add(item);
        }
      }
      if (items.isEmpty) {
        continue;
      }
      normalized.add(
        TerminalKeyboardRow(
          items: items,
          height: clampTerminalKeyboardRowHeight(row.height),
        ),
      );
    }
    final next = normalized.isEmpty ? defaultTerminalKeyboardRows : normalized;
    if (_listEquals(_terminalKeyboardRows, next)) {
      return;
    }
    _terminalKeyboardRows = List.of(next);
    notifyListeners();
    await _save();
  }

  Future<void> resetTerminalKeyboardRows() {
    return setTerminalKeyboardRows(defaultTerminalKeyboardRows);
  }

  Future<void> setTerminalSnippets(List<TerminalSnippet> snippets) async {
    final seen = <String>{};
    final normalized = <TerminalSnippet>[];
    for (final snippet in snippets) {
      if (!snippet.isValid || !seen.add(snippet.id)) {
        continue;
      }
      normalized.add(snippet);
    }
    if (_listEquals(_terminalSnippets, normalized)) {
      return;
    }
    _terminalSnippets = List.of(normalized);
    notifyListeners();
    await _save();
  }

  Future<void> setShowLocalShell(bool show) async {
    if (_showLocalShell == show) {
      return;
    }
    _showLocalShell = show;
    notifyListeners();
    await _save();
  }

  Future<void> setTerminalMouseInput(bool enabled) async {
    if (_terminalMouseInput == enabled) {
      return;
    }
    _terminalMouseInput = enabled;
    notifyListeners();
    await _save();
  }

  Future<void> setCloseTabOnExit(bool enabled) async {
    if (_closeTabOnExit == enabled) {
      return;
    }
    _closeTabOnExit = enabled;
    notifyListeners();
    await _save();
  }

  Future<void> setComposeVoiceButton(bool enabled) async {
    if (_composeVoiceButton == enabled) {
      return;
    }
    _composeVoiceButton = enabled;
    notifyListeners();
    await _save();
  }

  Future<void> setTerminalEnterSequence(TerminalEnterSequence sequence) async {
    if (_terminalEnterSequence == sequence) {
      return;
    }
    _terminalEnterSequence = sequence;
    notifyListeners();
    await _save();
  }

  Future<void> _pendingSave = Future<void>.value();

  Future<void> _save({TerminalFontOption? font, CustomFont? custom}) {
    // A concurrent slider update must snapshot the font after its import commits.
    final save = _pendingSave.then((_) => _persist(font, custom));
    _pendingSave = save.catchError((Object _) {});
    return save;
  }

  Future<void> _persist(TerminalFontOption? font, CustomFont? custom) async {
    await _repository.save(
      ThemePreferences(
        themeMode: _themeMode,
        palette: _palette,
        terminalFont: font ?? _terminalFont,
        customFont: font == null ? _customFont : custom,
        terminalFontSize: _terminalFontSize,
        terminalKeyboardRows: _terminalKeyboardRows,
        terminalSnippets: _terminalSnippets,
        showLocalShell: _showLocalShell,
        terminalMouseInput: _terminalMouseInput,
        closeTabOnExit: _closeTabOnExit,
        composeVoiceButton: _composeVoiceButton,
        terminalEnterSequence: _terminalEnterSequence,
      ),
    );
    if (font != null) {
      _terminalFont = font;
      _customFont = custom;
      notifyListeners();
    }
  }

  bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i += 1) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}
