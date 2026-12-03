#!/usr/bin/env bash
# The colour check (spec section 13, "The palette"; dark mode plan, call 10). Every colour the app
# draws is a palette name, so a colour written anywhere else is reported as file:line: kind: text.
#
#   scripts/check-colours.sh              the app folders under App/ (test targets aside) and
#                                         FermataScreens' sources
#   scripts/check-colours.sh <path>...    those files or folders instead
#   scripts/check-colours.sh --self-test  the fixtures in scripts/check-colours-fixtures: each file
#                                         named <kind>-… gives exactly one hit of that kind, and
#                                         allowed.swift gives none
#
# Exit 0 when nothing is found (or the self-test holds), 1 otherwise. The kinds:
#   components  a colour built from literal numbers: Color(red: 0.2 …), Color(.sRGB, red: …),
#               NSColor(srgbRed: …), NSColor(white: …), RGBA(red: 1 …), #colorLiteral(…)
#   hex         a # with 3, 4, 6 or 8 hex digits, in code or in a string (not &#123;)
#   function    rgb(, rgba(, hsl( or hsla(
#   named       .white, .black, .gray, Color.red, NSColor.systemBlue and the rest
#   semantic    a system colour: .primary, .secondary, .tint, NSColor.labelColor, .windowBackgroundColor,
#               Color(.labelColor), UIColor.label …
# .clear is allowed, and so is a palette name: NSColor.palette(.secondary), Color(palette: .text).
#
# Code is Swift, HTML, CSS and JavaScript; a line's // comment is not read. Three files hold colours
# that are not drawn as written and are left out (call 9; DM2's rulings):
#   Appearance/Palette.swift         the palette itself
#   Settings/AccountColours.swift    data: the colours new accounts are given, and the unknown grey
#   Appearance/CSSColourNames.swift  data about mail: CSS's named colours, for reading message bodies
# Asset catalogs and the app icon are art macOS draws; an app test holds the accent colour asset to
# the palette's `accent`.
set -euo pipefail
cd "$(dirname "$0")/.."

FIXTURES=scripts/check-colours-fixtures

scan() {
  find "$@" -type f \( -name '*.swift' -o -name '*.html' -o -name '*.htm' -o -name '*.css' -o -name '*.js' \) \
      ! -path '*/FermataScreens/Appearance/Palette.swift' \
      ! -path '*/FermataScreens/Settings/AccountColours.swift' \
      ! -path '*/FermataScreens/Appearance/CSSColourNames.swift' \
      -print0 \
    | sort -z \
    | xargs -0 perl -ne '
        BEGIN {
          my $names = "white|black|gray|grey|red|green|blue|orange|yellow|pink|purple|brown|cyan|mint|teal|indigo"
            . "|magenta|lightGray|darkGray|system[A-Z0-9]\\w*";
          my $appkit = "labelColor|secondaryLabelColor|tertiaryLabelColor|quaternaryLabelColor|quinaryLabelColor"
            . "|textColor|placeholderTextColor|selectedTextColor|textBackgroundColor|selectedTextBackgroundColor"
            . "|keyboardFocusIndicatorColor|unemphasizedSelectedTextColor|unemphasizedSelectedTextBackgroundColor"
            . "|linkColor|separatorColor|selectedContentBackgroundColor|unemphasizedSelectedContentBackgroundColor"
            . "|selectedMenuItemTextColor|gridColor|headerTextColor|alternatingContentBackgroundColors"
            . "|alternateSelectedControlTextColor|controlColor|controlBackgroundColor|controlTextColor"
            . "|disabledControlTextColor|selectedControlColor|selectedControlTextColor|windowBackgroundColor"
            . "|windowFrameTextColor|underPageBackgroundColor|findHighlightColor|highlightColor|shadowColor"
            . "|controlAccentColor|scrubberTexturedBackground";
          # An implicit member: a dot not after a name, a call, an optional or a subscript.
          my $member = "(?<![\\w?)\\]])\\.";
          @kinds = (
            [components => qr/#colorLiteral\(|\b(?:Color|NSColor|UIColor|CGColor|RGBA|init)\(\s*(?:\.\w+\s*,\s*)?(?:red|srgbRed|displayP3Red|calibratedRed|deviceRed|white|calibratedWhite|deviceWhite|genericGamma22White|gray|hue|calibratedHue|deviceHue)\s*:\s*[-+]?[0-9.]/],
            [hex => qr/(?<![&\w])#(?:[0-9A-Fa-f]{8}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{3,4})(?!\w)/],
            [function => qr/(?<![\w.])(?:rgba?|hsla?)\(/],
            [named => qr/(?:\b(?:Color|NSColor|UIColor|CGColor)\.|$member)(?:$names)(?![\w(])/],
            [semantic => qr/(?:\b(?:Color|NSColor|UIColor)\.|$member)(?<!palette\(\.)(?<!palette: \.)(?:primary|secondary|tertiary|quaternary|quinary|accentColor|tint)(?![\w(])|$member(?:$appkit)(?![\w(])|\b(?:NSColor|UIColor)\.(?!clear\b|palette\b|init\b)\w+|\bColor\((?:nsColor:|uiColor:)?\s*\.(?!palette\b|sRGB\b|sRGBLinear\b|displayP3\b)\w+/],
          );
        }
        my $code = $_;
        $code =~ s{(?<![:"\\])//.*$}{};
        for my $kind (@kinds) {
          if ($code =~ $kind->[1]) {
            (my $text = $_) =~ s/^\s+|\s+$//g;
            print "$ARGV:$.: $kind->[0]: $text\n";
            last;
          }
        }
        close ARGV if eof;
      '
}

if [ "${1:-}" = "--self-test" ]; then
  hits=$(scan "$FIXTURES")
  failed=false
  for file in "$FIXTURES"/*; do
    found=$(printf '%s\n' "$hits" | grep -c "^$file:" || true)
    case "$(basename "$file")" in
      allowed.*) expected=0 ;;
      *) expected=1 ;;
    esac
    kind=$(basename "$file"); kind=${kind%%-*}; kind=${kind%%.*}
    if [ "$found" != "$expected" ]; then
      echo "self-test: $file gave $found hits, not $expected" >&2
      failed=true
    elif [ "$expected" = 1 ] && ! printf '%s\n' "$hits" | grep -q "^$file:[0-9]*: $kind: "; then
      echo "self-test: $file was not reported as $kind" >&2
      failed=true
    fi
  done
  printf '%s\n' "$hits" | grep -v '^$' | grep "^$FIXTURES/allowed" >&2 || true
  [ "$failed" = false ] || exit 1
  echo "self-test: $(printf '%s\n' "$hits" | grep -c .) hits, one in each fixture, none in allowed.swift"
  exit 0
fi

if [ $# -gt 0 ]; then
  paths=("$@")
else
  # Every app folder, so a new one (the iOS app) is checked from its first commit; test targets
  # compare against values, and the Xcode project is generated.
  paths=(Packages/FermataScreens/Sources)
  for folder in App/*/; do
    case "$folder" in
      *Tests/ | *.xcodeproj/) ;;
      *) paths+=("${folder%/}") ;;
    esac
  done
fi
hits=$(scan "${paths[@]}")
if [ -n "$hits" ]; then
  printf '%s\n' "$hits"
  exit 1
fi
