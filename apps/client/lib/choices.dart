import 'package:flutter/material.dart';

// The same value is owned by the room, regardless of how it is picked.
class VoxPicker<T extends Object> extends StatelessWidget {
  const VoxPicker({
    super.key,
    required this.initialValue,
    required this.decoration,
    required this.items,
    required this.onChanged,
    this.hint,
    this.menuMaxHeight = 320,
  });

  final T? initialValue;
  final InputDecoration decoration;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final Widget? hint;
  final double menuMaxHeight;

  Widget _row(BuildContext context, DropdownMenuItem<T> item) {
    final color = Theme.of(context).colorScheme.primary;
    final chosen = item.value == initialValue;
    return Semantics(
      selected: chosen,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 11),
        decoration: BoxDecoration(
          color: chosen ? color.withValues(alpha: .14) : null,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          children: [
            Expanded(
              child: DefaultTextStyle.merge(
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: chosen ? color : null),
                child: item.child,
              ),
            ),
            const SizedBox(width: 10),
            Icon(chosen ? Icons.check_rounded : null, color: color, size: 20),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final size = MediaQuery.sizeOf(context);
    final label = decoration.labelText ?? '';
    final selected = items.indexWhere((item) => item.value == initialValue);
    final T? result;
    if (size.width < 620) {
      final scroll = ScrollController(
        initialScrollOffset: selected > 2 ? (selected - 2) * 52.0 : 0.0,
      );
      result = await showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.height * .65),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                    itemCount: items.length,
                    itemBuilder: (context, i) => InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: items[i].enabled
                          ? () => Navigator.pop(ctx, items[i].value)
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: _row(context, items[i]),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      scroll.dispose();
    } else {
      final trigger = context.findRenderObject()! as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()!
              as RenderBox;
      final top = trigger.localToGlobal(Offset.zero, ancestor: overlay);
      final width = trigger.size.width.clamp(190.0, overlay.size.width - 24);
      result = await showMenu<T>(
        context: context,
        semanticLabel: label,
        requestFocus: true,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(top.dx, top.dy + trigger.size.height + 6, width, 0),
          Offset.zero & overlay.size,
        ),
        constraints: BoxConstraints(
          minWidth: width,
          maxWidth: width,
          maxHeight: menuMaxHeight,
        ),
        menuPadding: const EdgeInsets.all(5),
        items: [
          for (final item in items)
            PopupMenuItem<T>(
              value: item.value,
              enabled: item.enabled,
              padding: EdgeInsets.zero,
              height: 44,
              child: _row(context, item),
            ),
        ],
      );
    }
    if (context.mounted && result != null && result != initialValue) {
      onChanged?.call(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = items.where((it) => it.value == initialValue).firstOrNull;
    final enabled = onChanged != null && items.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? () => _pick(context) : null,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            isEmpty: false,
            decoration: decoration.copyWith(
              enabled: enabled,
              suffixIcon: Icon(
                Icons.expand_more_rounded,
                color: enabled ? scheme.primary : scheme.outline,
              ),
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
            child: DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                color: enabled ? scheme.onSurface : scheme.outline,
              ),
              child: item?.child ?? hint ?? const Text('请选择'),
            ),
          ),
        ),
      ),
    );
  }
}

class ChoiceStrip<T> extends StatelessWidget {
  const ChoiceStrip({
    super.key,
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    this.caption,
  });
  final String title;
  final String? caption;
  final T value;
  final List<(T, IconData, String)> items;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 9),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, item) in items.indexed) ...[
              if (i != 0) const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  selected: value == item.$1,
                  button: true,
                  child: Material(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: value == item.$1 ? accent : theme.dividerColor,
                      ),
                    ),
                    color: value == item.$1
                        ? accent.withValues(alpha: .15)
                        : theme.scaffoldBackgroundColor,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onChanged == null
                          ? null
                          : () => onChanged!(item.$1),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 2,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item.$2,
                                  color: value == item.$1
                                      ? accent
                                      : theme.colorScheme.onSurfaceVariant,
                                  size: 20,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.$3,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: onChanged == null
                                        ? theme.disabledColor
                                        : value == item.$1
                                        ? accent
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (value == item.$1)
                            Positioned(
                              top: 5,
                              right: 5,
                              child: Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: accent,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Text(
              caption!,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ),
      ],
    );
  }
}
