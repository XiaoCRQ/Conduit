import 'dart:io';
import 'dart:typed_data';

import 'package:conduit/core/theme/custom_font_file.dart';
import 'package:conduit/core/theme/terminal_appearance.dart';
import 'package:conduit/core/theme/theme_controller.dart';
import 'package:conduit/core/theme/theme_preferences_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_doubles.dart';

void main() {
  test('changing size during a font save keeps the new selection', () async {
    final repository = ThemePreferencesRepository(InMemorySecureStorage());
    final controller = ThemeController(repository);
    final selection = controller.setTerminalFont(
      TerminalFontOption.systemMonospace,
    );
    await Future<void>.value();
    await Future.wait([selection, controller.setTerminalFontSize(16)]);
    final saved = await repository.load();
    expect(saved.terminalFont, TerminalFontOption.systemMonospace);
    expect(saved.terminalFontSize, 16);
  });

  test('rejects a truncated head table despite a valid directory', () async {
    final bytes = await File(
      'assets/fonts/AtkynsonMonoNerdFontMono-Regular.otf',
    ).readAsBytes();
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < data.getUint16(4); i++) {
      final entry = 12 + i * 16;
      if (data.getUint32(entry) == 0x68656164) {
        data.setUint32(entry + 12, 1);
      }
    }
    final dir = await Directory.systemTemp.createTemp();
    final bad = await File('${dir.path}/bad.otf').writeAsBytes(bytes);
    await expectLater(readCustomFont(bad.path), throwsFormatException);
    await bad.delete();
    await dir.delete();
  });

  test('imports a private copy, restores it and keeps it across switches', () async {
    final dir = await Directory.systemTemp.createTemp();
    final repository = ThemePreferencesRepository(InMemorySecureStorage());
    final loaded = <String>[];
    ThemeController controller() => ThemeController(
      repository,
      fontDirectory: () async => dir,
      loadFont: (family, bytes) async {
        loaded.add(family);
      },
    );
    final first = controller();
    const path = 'fronts/CaskaydiaCoveKaiTiNF-Regular.ttf';
    await first.importCustomFont(path, 'Test.TTF');
    expect(first.terminalFont, TerminalFontOption.custom);
    expect(first.terminalFontFallback.first, 'CaskaydiaCoveKaiTiNF');
    expect(loaded.single, first.terminalFontFamily);
    await expectLater(
      first.importCustomFont('pubspec.yaml', 'broken.ttf'),
      throwsFormatException,
    );
    expect(first.customFontName, 'Test.TTF');
    final restored = controller();
    await restored.load();
    expect(restored.terminalFontFamily, first.terminalFontFamily);
    await restored.setTerminalFont(TerminalFontOption.systemMonospace);
    final next = controller();
    await next.load();
    expect(next.terminalFontFamily, 'monospace');
    expect(next.customFontName, 'Test.TTF');
    await next.setTerminalFont(TerminalFontOption.custom);
    expect(next.terminalFontFamily, first.terminalFontFamily);
    await next.removeCustomFont();
    expect(next.terminalFont, TerminalFontOption.atkynsonNerdFont);
    expect(await dir.list().isEmpty, isTrue);
    await dir.delete();
  });

  test('custom backup without a local file falls back to Nerd Font', () async {
    final repository = ThemePreferencesRepository(InMemorySecureStorage());
    final controller = ThemeController(repository);
    await controller.setTerminalFont(TerminalFontOption.systemMonospace);
    await controller.setTerminalFont(TerminalFontOption.custom);
    expect(controller.terminalFont, TerminalFontOption.atkynsonNerdFont);
    await expectLater(readCustomFont('pubspec.yaml'), throwsFormatException);
  });
}
