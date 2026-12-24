#!/usr/bin/env python3
"""Calculate opaque token contrast and collect source hints, never UI proof."""
import argparse
import json
from pathlib import Path
import re


def luminance(hex_value):
    channels = [(hex_value >> shift & 255) / 255 for shift in (16, 8, 0)]
    channels = [value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4 for value in channels]
    return sum(value * weight for value, weight in zip(channels, (0.2126, 0.7152, 0.0722)))


def contrast(a, b):
    light, dark = sorted([luminance(a), luminance(b)], reverse=True)
    return (light + 0.05) / (dark + 0.05)


def inspect(root):
    style = (root / 'Sources/MyWorkout/WorkoutStyle.swift').read_text()
    tokens = {}
    for name, light, dark, high_light, high_dark in re.findall(
            r'static let (\w+) = adaptive\(0x([0-9A-Fa-f]{6}), 0x([0-9A-Fa-f]{6}), increased: \(0x([0-9A-Fa-f]{6}), 0x([0-9A-Fa-f]{6})\)\)', style):
        tokens[name] = tuple(int(value, 16) for value in (light, dark, high_light, high_dark))
    tokens.update({name: (int(value, 16),) * 4 for name, value in re.findall(r'static let (\w+) = color\(0x([0-9A-Fa-f]{6})\)', style)})
    pairs = [('ink', 'paper'), ('ink', 'surface'), ('muted', 'paper'), ('muted', 'surface'),
             ('accent', 'paper'), ('accent', 'surface'), ('danger', 'surface'), ('onAccent', 'accent'), ('heroText', 'abyss'),
             ('actionInk', 'action'), ('ink', 'peach'), ('glow', 'hero'), ('action', 'hero'),
             ('coachSuccess', 'coachSuccessSurface'), ('danger', 'coachFailureSurface')]
    results = []
    for foreground, background in pairs:
        if foreground not in tokens or background not in tokens: raise ValueError('Missing required design token')
        for index, appearance in enumerate(['light', 'dark', 'light-increased', 'dark-increased']):
            ratio = contrast(tokens[foreground][index], tokens[background][index])
            results.append({'foreground': foreground, 'background': background, 'appearance': appearance,
                            'ratio': round(ratio, 3), 'minimum': 4.5, 'passed': ratio >= 4.5})
    hints = []
    for path in sorted((root / 'Sources/MyWorkout').glob('*.swift')):
        lines = path.read_text().splitlines()
        for number, line in enumerate(lines, 1):
            kinds = []
            if re.search(r'\.font\(\.system\(size:', line): kinds.append('fixed-font-size')
            if re.search(r'\bText(?:Field|Editor)?\("', line): kinds.append('hard-coded-user-text')
            context = '\n'.join(lines[max(0, number - 5):number + 5])
            if 'Image(systemName:' in line and 'Button' in context and 'accessibilityLabel' not in context and 'Label(' not in context:
                kinds.append('possible-unlabeled-icon-button')
            if 'Button' in context and any(float(size) < 44 for size in re.findall(r'(?:minHeight|minWidth|height|width):\s*(\d+(?:\.\d+)?)', line)):
                kinds.append('possible-undersized-target-or-child-icon')
            for kind in kinds: hints.append({'file': str(path.relative_to(root)), 'line': number, 'kind': kind})
    return {'contrastPassed': all(item['passed'] for item in results), 'opaqueTextTokenPairs': results,
            'contrastScope': 'Opaque named text pairs only. Alpha, materials, imagery, pressed states and actual rendered contrast remain unverified.',
            'sourceHints': hints, 'hintsAreFailures': False,
            'hintScope': 'Heuristic locations for review, including false positives. Not proof of localization, label or target-size behavior.'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = inspect(args.root)
    args.output.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({'contrastPassed': report['contrastPassed'], 'textPairs': len(report['opaqueTextTokenPairs']), 'sourceHints': len(report['sourceHints']), 'report': str(args.output)}))
    raise SystemExit(0 if report['contrastPassed'] else 1)


if __name__ == '__main__': main()
