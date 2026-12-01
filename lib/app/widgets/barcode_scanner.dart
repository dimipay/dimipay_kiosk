import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class BarcodeScanner extends StatefulWidget {
  const BarcodeScanner({super.key, required this.child, required this.onKey});

  final Widget child;
  final Function(String input) onKey;

  @override
  State<BarcodeScanner> createState() => _BarcodeScannerState();
}

class _BarcodeScannerState extends State<BarcodeScanner> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'BarcodeScanner');
  String _input = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeyboardListener(
        autofocus: true,
        focusNode: _focusNode,
        onKeyEvent: _handleKeyEvent,
        child: widget.child,
      );

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) {
      return;
    }

    final String? character = event.character;
    if (_isSubmitKey(event.logicalKey, character)) {
      _submitInput();
      return;
    }

    if (character == null || character.isEmpty) {
      return;
    }

    final String printable = _printableOnly(character);
    if (printable.isNotEmpty) {
      _input += printable;
    }
  }

  bool _isSubmitKey(LogicalKeyboardKey key, String? character) {
    return key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        character == '\n' ||
        character == '\r';
  }

  String _printableOnly(String value) {
    return value.runes
        .where((rune) => rune >= 0x20 && rune != 0x7f)
        .map(String.fromCharCode)
        .join();
  }

  void _submitInput() {
    final String input = _input.trim();
    _input = '';

    if (input.isNotEmpty) {
      widget.onKey(input);
    }
  }
}
