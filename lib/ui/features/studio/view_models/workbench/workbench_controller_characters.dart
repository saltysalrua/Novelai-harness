part of 'workbench_controller.dart';

mixin _WorkbenchCharactersMixin on _WorkbenchControllerCore {
  void setCharacterPrompts(List<NaiCharacterPrompt> characters) {
    final resetToAiPosition =
        characters.isEmpty ||
        (_params.characterPrompts.isEmpty &&
            !characters.any((c) => c.useCustomPosition));
    updateParams(
      _params.copyWith(
        characterPrompts: characters,
        characterAiPosition: resetToAiPosition ? true : null,
      ),
    );
  }

  int get characterPromptLimit => _params.model.maxCharacterPrompts;

  bool get isCharacterPromptFull =>
      _params.model.maxCharacterPrompts == 0 ||
      _params.characterPrompts.length >= _params.model.maxCharacterPrompts;

  void setEditingCharacterPositions(bool editing) {
    if (!isAlive || isEditingCharacterPositions == editing) return;
    _wasEditingCharacters = editing;
    if (editing) {
      _canvasMode.enter(CanvasInteractionMode.characterPosition);
      if (_params.characterAiPosition) {
        _params = _params.copyWith(characterAiPosition: false);
        scheduleParameterSave();
      }
      if ((_selectedCharacterId == null ||
              !_params.characterPrompts.any(
                (c) => c.id == _selectedCharacterId,
              )) &&
          _params.characterPrompts.isNotEmpty) {
        _selectedCharacterId = _params.characterPrompts.first.id;
      }
    } else {
      _canvasMode.exit(CanvasInteractionMode.characterPosition);
    }
    _broadcastShell();
  }

  void selectCharacterId(String? id) {
    if (_selectedCharacterId == id) return;
    _selectedCharacterId = id;
    if (isEditingCharacterPositions) {
      _broadcastShell();
    } else {
      notifyListeners();
    }
  }

  void cycleSelectedCharacter(int delta) {
    final characters = _params.characterPrompts;
    if (characters.length <= 1) return;

    final currentIndex = characters.indexWhere(
      (c) => c.id == _selectedCharacterId,
    );
    final baseIndex = currentIndex >= 0 ? currentIndex : 0;
    final targetIndex = (baseIndex + delta) % characters.length;
    selectCharacterId(characters[targetIndex].id);
  }

  void updateCharacterCoordinates(String id, double x, double y) {
    final model = _params.model;
    final finalX = model.supportsFreeCharacterPositioning
        ? x.clamp(0.0, 1.0)
        : NaiCharacterPositionLayout.gridQuantize(x);
    final finalY = model.supportsFreeCharacterPositioning
        ? y.clamp(0.0, 1.0)
        : NaiCharacterPositionLayout.gridQuantize(y);

    final updated = [
      for (final c in _params.characterPrompts)
        if (c.id == id)
          c.copyWith(
            useCustomPosition: true,
            positionX: finalX,
            positionY: finalY,
          )
        else
          c,
    ];

    updateParams(
      _params.copyWith(characterPrompts: updated, characterAiPosition: false),
    );
  }

  void setCharacterAiPosition(bool aiPosition) {
    var editingChanged = false;
    if (aiPosition && isEditingCharacterPositions) {
      _wasEditingCharacters = false;
      _canvasMode.exit(CanvasInteractionMode.characterPosition);
      editingChanged = true;
    }
    final prev = _params;
    _params = _params.copyWith(characterAiPosition: aiPosition);
    _notifyForParamTransition(prev, _params, editingChanged: editingChanged);
    scheduleParameterSave();
  }

  void addCharacterPrompt({
    String? name,
    NaiCharacterGender? gender,
    String? prompt,
    String? negativePrompt,
  }) {
    if (isCharacterPromptFull) return;
    final initialPrompt =
        prompt ??
        (gender == null ? '' : _params.model.initialCharacterPrompt(gender));
    final initialNegative =
        negativePrompt ??
        (gender == null ? '' : NaiCharacterPrompt.presetNegativePrompt);
    final character = NaiCharacterPrompt.create(
      name:
          name ??
          _host.l10n.charPromptDefaultName(_params.characterPrompts.length + 1),
      prompt: initialPrompt,
      negativePrompt: initialNegative,
    );
    _selectedCharacterId = character.id;
    setCharacterPrompts([..._params.characterPrompts, character]);
  }

  void updateCharacterPrompt(NaiCharacterPrompt updated) {
    setCharacterPrompts([
      for (final c in _params.characterPrompts)
        if (c.id == updated.id) updated else c,
    ]);
  }

  void removeCharacterPrompt(String id) {
    final remaining = _params.characterPrompts
        .where((c) => c.id != id)
        .toList();
    if (_selectedCharacterId == id) {
      _selectedCharacterId = remaining.isNotEmpty ? remaining.first.id : null;
    }
    setCharacterPrompts(remaining);
  }

  /// 移除指定角色并返回恢复快照（用于撤回弹窗）
  ({NaiCharacterPrompt character, int index, String? previousSelectedId})?
  removeCharacterPromptWithUndo(String id) {
    final idx = _params.characterPrompts.indexWhere((c) => c.id == id);
    if (idx < 0) return null;
    final removed = _params.characterPrompts[idx];
    final previousSelectedId = _selectedCharacterId;
    removeCharacterPrompt(id);
    return (
      character: removed,
      index: idx,
      previousSelectedId: previousSelectedId,
    );
  }

  /// 撤回移除的角色卡片并插回原位
  void restoreCharacterPrompt(
    NaiCharacterPrompt character,
    int index, {
    String? previousSelectedId,
  }) {
    if (_params.characterPrompts.any((c) => c.id == character.id)) return;
    final next = List<NaiCharacterPrompt>.of(_params.characterPrompts);
    next.insert(index.clamp(0, next.length), character);
    if (previousSelectedId == character.id) {
      _selectedCharacterId = character.id;
    }
    setCharacterPrompts(next);
  }
}
