unit ChordSVGLib;

{
  ChordSVGLib — Guitar chord SVG diagram library.

  This unit provides all types, constants, and functions needed to generate
  SVG chord diagrams programmatically.  The companion CLI tool (chordsvg.pas)
  is a thin wrapper around this unit.

  Typical usage:

    uses ChordSVGLib;

    var
      Frets : TChordFrets;
      Theme : TTheme;
      SVG   : string;
    begin
      ParseFrets('x 3 2 0 1 0', Frets);
      Theme := THEME_DARK;
      SVG   := ChordToSVG('C', Frets, Theme);
      WriteLn(SVG);
    end.

  For multi-chord sheets:

    var
      Chords : TChordList;
      SVG    : string;
    begin
      SetLength(Chords, 2);
      ParseFrets('x 3 2 0 1 0', Chords[0].Frets); Chords[0].Name := 'C';
      ParseFrets('x 0 2 2 1 0', Chords[1].Frets); Chords[1].Name := 'Am';
      SVG := ChordSheetToSVG(Chords, THEME_LIGHT, 794, 1123,
                             'My Songs', 'Key of C', 1, 1);
    end.
}

{$mode objfpc}{$H+}

interface

uses
  SysUtils, StrUtils, Math, Classes;

// ===========================================================================
// Constants — layout geometry
// ===========================================================================

const
  /// <summary>Number of strings on the instrument (6 for standard guitar).</summary>
  CS_NUM_STRINGS = 6;

  /// <summary>Number of fret slots shown in each chord diagram.</summary>
  CS_FRETS_SHOWN = 5;

  /// <summary>Pixel padding to the left of the string grid (room for fret labels).</summary>
  CS_PAD_LEFT    = 36;

  /// <summary>Pixel padding to the right of the string grid.</summary>
  CS_PAD_RIGHT   = 20;

  /// <summary>Pixel padding above the string grid (chord name + open/mute markers).</summary>
  CS_PAD_TOP     = 90;

  /// <summary>Pixel padding below the string grid.</summary>
  CS_PAD_BOTTOM  = 30;

  /// <summary>Horizontal distance in pixels between adjacent string lines.</summary>
  CS_STR_SPC     = 28;

  /// <summary>Vertical distance in pixels between adjacent fret lines.</summary>
  CS_FRET_SPC    = 38;

  /// <summary>Height in pixels of the nut rectangle.</summary>
  CS_NUT_H       = 10;

  /// <summary>Radius in pixels of a fretted-note dot.</summary>
  CS_DOT_R       = 12;

  /// <summary>Radius in pixels of an open-string circle.</summary>
  CS_OPEN_R      = 7;

  /// <summary>Half-arm length in pixels of a muted-string X marker.</summary>
  CS_MUTE_SZ     = 7;

  /// <summary>Height in pixels of a barre chord pill.</summary>
  CS_BARRE_H     = 14;

  /// <summary>
  ///   Distance in pixels that open/mute markers are placed above the top
  ///   fret line (or nut).
  /// </summary>
  CS_MARKER_OFF  = 22;

  /// <summary>
  ///   Native width in pixels of a single chord cell.
  ///   Equals CS_PAD_LEFT + (CS_NUM_STRINGS-1)*CS_STR_SPC + CS_PAD_RIGHT = 196.
  /// </summary>
  CS_CELL_W = CS_PAD_LEFT + (CS_NUM_STRINGS - 1) * CS_STR_SPC + CS_PAD_RIGHT;

  /// <summary>
  ///   Native height in pixels of a single chord cell.
  ///   Equals CS_PAD_TOP + CS_FRETS_SHOWN*CS_FRET_SPC + CS_PAD_BOTTOM = 340.
  /// </summary>
  CS_CELL_H = CS_PAD_TOP + CS_FRETS_SHOWN * CS_FRET_SPC + CS_PAD_BOTTOM;

// ---------------------------------------------------------------------------
// Constants — page sizes (96 dpi, A4/Letter-ish)
// ---------------------------------------------------------------------------

  /// <summary>Width in pixels of a portrait-orientation page (≈ A4 at 96 dpi).</summary>
  CS_PAGE_PORTRAIT_W  = 794;

  /// <summary>Height in pixels of a portrait-orientation page.</summary>
  CS_PAGE_PORTRAIT_H  = 1123;

  /// <summary>Width in pixels of a landscape-orientation page.</summary>
  CS_PAGE_LANDSCAPE_W = 1123;

  /// <summary>Height in pixels of a landscape-orientation page.</summary>
  CS_PAGE_LANDSCAPE_H = 794;

  /// <summary>Outer margin in pixels applied on all four sides of a page.</summary>
  CS_PAGE_MARGIN      = 40;

// ---------------------------------------------------------------------------
// Constants — sheet grid (fixed chord counts per page)
// ---------------------------------------------------------------------------

  /// <summary>Number of chord columns on a portrait page (3 × 3 = 9 per page).</summary>
  CS_PORTRAIT_COLS  = 3;

  /// <summary>Number of chord rows on a portrait page.</summary>
  CS_PORTRAIT_ROWS  = 3;

  /// <summary>Number of chord columns on a landscape page (4 × 2 = 8 per page).</summary>
  CS_LANDSCAPE_COLS = 4;

  /// <summary>Number of chord rows on a landscape page.</summary>
  CS_LANDSCAPE_ROWS = 2;

// ---------------------------------------------------------------------------
// Constants — header geometry
// ---------------------------------------------------------------------------

  /// <summary>Header height in pixels when both a title and subtitle are present.</summary>
  CS_HEADER_H_TITLE    = 70;

  /// <summary>Header height in pixels when only a subtitle (e.g. page N of M) is shown.</summary>
  CS_HEADER_H_SUBTITLE = 48;

  /// <summary>Font size in pixels used for the page title.</summary>
  CS_TITLE_FONT_SIZE    = 28;

  /// <summary>Font size in pixels used for the page subtitle.</summary>
  CS_SUBTITLE_FONT_SIZE = 16;

// ===========================================================================
// Types
// ===========================================================================

type
  /// <summary>
  ///   A single fret value for one string.
  ///   -1 = muted (x), 0 = open, 1..24 = fret number.
  /// </summary>
  TFretValue = -1..24;

  /// <summary>
  ///   An array of CS_NUM_STRINGS fret values representing a complete chord
  ///   voicing, ordered low-E (index 0) to high-E (index CS_NUM_STRINGS-1).
  /// </summary>
  TChordFrets = array[0..CS_NUM_STRINGS - 1] of TFretValue;

  /// <summary>
  ///   A named chord entry pairing a display name with a fret voicing.
  /// </summary>
  TChordEntry = record
    /// <summary>Display name shown above the chord diagram, e.g. "Cmaj7".</summary>
    Name  : string;
    /// <summary>Fret values for this voicing.</summary>
    Frets : TChordFrets;
  end;

  /// <summary>A dynamic array of chord entries used for sheet layouts.</summary>
  TChordList = array of TChordEntry;

  /// <summary>
  ///   A single page of a multi-page chord sheet.
  ///   Each page has its own chord list and an optional title that overrides
  ///   the global sheet title (populated from "--- Page Title" lines in input files).
  /// </summary>
  TPage = record
    /// <summary>Chord entries to lay out on this page.</summary>
    Chords        : TChordList;
    /// <summary>
    ///   Per-page title override.  Empty string means use the global title
    ///   supplied to the sheet-rendering function.
    /// </summary>
    TitleOverride : string;
  end;

  /// <summary>A dynamic array of pages forming a complete chord book.</summary>
  TPageList = array of TPage;

  /// <summary>
  ///   A complete colour theme for chord diagram rendering.
  ///   All colour values are CSS hex strings (e.g. '#1a1a2e').
  /// </summary>
  TTheme = record
    /// <summary>Diagram background colour.</summary>
    Background   : string;
    /// <summary>Chord name text colour.</summary>
    ChordName    : string;
    /// <summary>Nut rectangle fill colour.</summary>
    Nut          : string;
    /// <summary>Fret line stroke colour.</summary>
    Fret         : string;
    /// <summary>String line stroke colour.</summary>
    Str          : string;
    /// <summary>Fretted-note dot and barre pill fill colour.</summary>
    Dot          : string;
    /// <summary>Open-string circle stroke colour.</summary>
    Open         : string;
    /// <summary>Muted-string X marker stroke colour.</summary>
    Mute         : string;
    /// <summary>Fret position label (e.g. "5fr") text colour.</summary>
    FretLbl      : string;
    /// <summary>Page title text colour.</summary>
    TitleText    : string;
    /// <summary>Page subtitle text colour.</summary>
    SubtitleText : string;
  end;

  /// <summary>
  ///   Settings parsed from a chord input file (.txt).
  ///   Fields are empty strings when the corresponding directive was absent.
  /// </summary>
  TFileSettings = record
    /// <summary>Theme name from a "theme:" directive.  One of 'dark', 'light', 'bw'.</summary>
    ThemeOverride       : string;
    /// <summary>Orientation from an "orientation:" directive.  'portrait' or 'landscape'.</summary>
    OrientationOverride : string;
    /// <summary>Title from a "title:" directive.</summary>
    Title               : string;
    /// <summary>Subtitle from a "subtitle:" directive.</summary>
    Subtitle            : string;
  end;

// ---------------------------------------------------------------------------
// Built-in theme constants
// ---------------------------------------------------------------------------

const
  /// <summary>
  ///   Dark theme: navy background with warm gold dots and cream text.
  ///   Best for screens and dark-mode documents.
  /// </summary>
  THEME_DARK: TTheme = (
    Background   : '#1a1a2e';
    ChordName    : '#e8d5b7';
    Nut          : '#e8d5b7';
    Fret         : '#4a4a6a';
    Str          : '#6b6b8a';
    Dot          : '#c8a96e';
    Open         : '#c8a96e';
    Mute         : '#e05555';
    FretLbl      : '#9a9ab0';
    TitleText    : '#e8d5b7';
    SubtitleText : '#9a9ab0'
  );

  /// <summary>
  ///   Light theme: warm cream background with steel-blue dots.
  ///   Suitable for light-mode documents and low-contrast printing.
  /// </summary>
  THEME_LIGHT: TTheme = (
    Background   : '#f5f0e8';
    ChordName    : '#1a1a2e';
    Nut          : '#1a1a2e';
    Fret         : '#b0a898';
    Str          : '#8a8a7a';
    Dot          : '#2a6496';
    Open         : '#2a6496';
    Mute         : '#c0392b';
    FretLbl      : '#555577';
    TitleText    : '#1a1a2e';
    SubtitleText : '#555577'
  );

  /// <summary>
  ///   Black-and-white theme: pure white background, black ink.
  ///   Ideal for laser/inkjet printing and photocopying.
  /// </summary>
  THEME_BW: TTheme = (
    Background   : '#ffffff';
    ChordName    : '#000000';
    Nut          : '#000000';
    Fret         : '#888888';
    Str          : '#555555';
    Dot          : '#000000';
    Open         : '#000000';
    Mute         : '#000000';
    FretLbl      : '#444444';
    TitleText    : '#000000';
    SubtitleText : '#444444'
  );

// ===========================================================================
// Public API — parsing
// ===========================================================================

/// <summary>
///   Parses a whitespace-separated fret string into a TChordFrets array.
/// </summary>
/// <param name="S">
///   A string of exactly CS_NUM_STRINGS values separated by spaces or tabs.
///   Use 'x' or '-' for muted strings, '0' for open, '1'..'24' for fret numbers.
///   Example: 'x 3 2 0 1 0'
/// </param>
/// <param name="Frets">
///   Output: the parsed fret values.  Only valid when the function returns True.
/// </param>
/// <returns>
///   True if exactly CS_NUM_STRINGS valid tokens were parsed; False otherwise.
/// </returns>
function ParseFrets(const S: string; out Frets: TChordFrets): Boolean;

/// <summary>
///   Parses a colon-separated chord argument of the form "Name:fret1 fret2 ...".
///   This format is used on the CLI for inline chord lists.
/// </summary>
/// <param name="S">
///   A string in the form "ChordName:x 3 2 0 1 0".
///   The chord name must not contain a colon.
/// </param>
/// <param name="Entry">
///   Output: the parsed chord entry.  Only valid when the function returns True.
/// </param>
/// <returns>True on success; False if the colon is missing or frets are invalid.</returns>
function ParseChordArg(const S: string; out Entry: TChordEntry): Boolean;

/// <summary>
///   Reads a chord input file and populates a page list with chord data.
/// </summary>
/// <remarks>
///   File format:
///     # comment lines
///     title: Sheet Title
///     subtitle: Subtitle text
///     theme: dark | light | bw
///     orientation: portrait | landscape
///     C        x 3 2 0 1 0
///     Am       x 0 2 2 1 0
///     ---                     (page break, no title)
///     --- Minor Chords        (page break with per-page title override)
///     Dm       x x 0 2 3 1
///
///   Directives must precede chord lines (or can appear anywhere; the last
///   occurrence wins).  Inline # comments are stripped from all lines.
///   Unrecognised lines are skipped with a warning to StdErr.
/// </remarks>
/// <param name="Path">Filesystem path to the chord text file.</param>
/// <param name="Pages">
///   Output: a TPageList where each element corresponds to a logical page
///   delimited by '---' separators.  If no '---' appears the entire file
///   is a single page.
/// </param>
/// <param name="FileSettings">
///   Output: directives parsed from the file header.  Fields are empty
///   when the corresponding directive was absent.
/// </param>
/// <returns>True if the file was read successfully; False on I/O error.</returns>
function ParseInputFile(const Path: string;
  out Pages: TPageList;
  out FileSettings: TFileSettings): Boolean;

// ===========================================================================
// Public API — theme helpers
// ===========================================================================

/// <summary>
///   Returns the built-in TTheme constant matching a theme name string.
///   Comparison is case-insensitive.
/// </summary>
/// <param name="Name">One of 'dark', 'light', or 'bw'.</param>
/// <returns>
///   THEME_DARK for 'dark' or any unrecognised name,
///   THEME_LIGHT for 'light', THEME_BW for 'bw'.
/// </returns>
function ThemeFromName(const Name: string): TTheme;

// ===========================================================================
// Public API — SVG rendering
// ===========================================================================

/// <summary>
///   Renders a single chord diagram as a self-contained SVG string.
/// </summary>
/// <remarks>
///   The output SVG is CS_CELL_W × CS_CELL_H pixels at scale 1.0.
///   It includes the XML declaration and a background rectangle.
/// </remarks>
/// <param name="ChordName">Display name rendered above the diagram, e.g. "Cmaj7".</param>
/// <param name="Frets">
///   Fret values for each string.  Use ParseFrets to populate from a string.
/// </param>
/// <param name="Theme">Colour theme; use one of THEME_DARK, THEME_LIGHT, THEME_BW.</param>
/// <returns>Complete SVG document as a string.</returns>
function ChordToSVG(const ChordName: string;
  const Frets: TChordFrets;
  const Theme: TTheme): string;

/// <summary>
///   Renders a page of chord diagrams laid out in a fixed grid.
/// </summary>
/// <remarks>
///   Grid dimensions are determined by page orientation:
///     Portrait  (PageW &lt; PageH): CS_PORTRAIT_COLS  × CS_PORTRAIT_ROWS  (3×3, 9 chords)
///     Landscape (PageW &gt; PageH): CS_LANDSCAPE_COLS × CS_LANDSCAPE_ROWS (4×2, 8 chords)
///
///   Chords are scaled uniformly to fill the grid area below the header.
///   Scale is capped at 1.0 so diagrams are never enlarged beyond native size.
///   Excess chords beyond the grid capacity are silently ignored; call this
///   function once per page with at most ChordsPerPage chords.
///
///   Header rendering:
///     Title + Subtitle: CS_HEADER_H_TITLE pixels reserved.
///     Subtitle only   : CS_HEADER_H_SUBTITLE pixels reserved.
///     Neither         : no header space reserved.
///   When PageCount &gt; 1, " (N of M)" is automatically appended to the subtitle.
/// </remarks>
/// <param name="Chords">
///   Chord entries to render.  Length should not exceed the grid capacity.
/// </param>
/// <param name="Theme">Colour theme.</param>
/// <param name="PageW">Page width in pixels.</param>
/// <param name="PageH">Page height in pixels.</param>
/// <param name="Title">
///   Page title text, rendered at the top in CS_TITLE_FONT_SIZE bold Georgia.
///   Pass an empty string to suppress the title.
/// </param>
/// <param name="Subtitle">
///   Page subtitle text, rendered below the title in italic.
///   Pass an empty string to suppress the subtitle.
/// </param>
/// <param name="PageNum">1-based index of this page (used in "N of M" suffix).</param>
/// <param name="PageCount">Total number of pages (used in "N of M" suffix).</param>
/// <returns>
///   Complete SVG document as a string, or an empty string if Chords is empty.
/// </returns>
function ChordSheetToSVG(const Chords: TChordList;
  const Theme: TTheme;
  PageW, PageH: Integer;
  const Title, Subtitle: string;
  PageNum, PageCount: Integer): string;

/// <summary>
///   Returns the maximum number of chords that fit on a single page.
/// </summary>
/// <param name="IsLandscape">True for landscape orientation, False for portrait.</param>
/// <returns>
///   CS_LANDSCAPE_COLS * CS_LANDSCAPE_ROWS for landscape,
///   CS_PORTRAIT_COLS  * CS_PORTRAIT_ROWS  for portrait.
/// </returns>
function ChordsPerPage(IsLandscape: Boolean): Integer;

// ===========================================================================
// Public API — utility
// ===========================================================================

/// <summary>
///   Converts a chord name to a safe filesystem basename by replacing
///   characters outside [A-Za-z0-9\-_#] with underscores.
/// </summary>
/// <param name="S">Input chord name, e.g. "Cmaj7" or "F#m".</param>
/// <returns>A string suitable for use as a filename without extension.</returns>
function SafeFilename(const S: string): string;

/// <summary>
///   Ensures a directory path ends with the platform directory separator.
/// </summary>
/// <param name="Dir">Input directory path, with or without trailing separator.</param>
/// <returns>Dir with a trailing separator appended if it was absent.</returns>
function EnsureTrailingSep(const Dir: string): string;

/// <summary>
///   Writes SVG text to a file, logging the path to StdErr on success.
///   Halts the program with exit code 3 on I/O failure.
/// </summary>
/// <param name="SVGText">The SVG content to write.</param>
/// <param name="Path">Destination file path.</param>
procedure WriteToFile(const SVGText, Path: string);

/// <summary>
///   Writes pages as individual numbered SVG files: Stem_1.svg, Stem_2.svg, ...
/// </summary>
/// <remarks>
///   The per-page title is resolved as: TPage.TitleOverride if non-empty,
///   otherwise GlobalTitle.  The subtitle is shared across all pages, with
///   a " (N of M)" suffix appended automatically when there is more than one page.
/// </remarks>
/// <param name="Pages">Page list to render.</param>
/// <param name="Theme">Colour theme.</param>
/// <param name="PageW">Page width in pixels.</param>
/// <param name="PageH">Page height in pixels.</param>
/// <param name="Stem">
///   Output filename stem.  Files are named Stem_1.svg, Stem_2.svg, etc.
/// </param>
/// <param name="GlobalTitle">Title to use when a page has no TitleOverride.</param>
/// <param name="GlobalSubtitle">Subtitle applied to every page.</param>
procedure WritePagesOutput(const Pages: TPageList;
  const Theme: TTheme;
  PageW, PageH: Integer;
  const Stem, GlobalTitle, GlobalSubtitle: string);

/// <summary>
///   Renders each chord in every page as an individual SVG file.
/// </summary>
/// <remarks>
///   Output filenames are derived from each chord's Name field via SafeFilename.
///   Duplicate names are disambiguated with a numeric suffix:
///   C.svg, C_2.svg, C_3.svg, etc.
/// </remarks>
/// <param name="Pages">Page list containing all chords to render.</param>
/// <param name="Theme">Colour theme.</param>
/// <param name="Dir">
///   Output directory.  An empty string means the current working directory.
///   A trailing separator is appended automatically if absent.
/// </param>
procedure WriteIndividualOutput(const Pages: TPageList;
  const Theme: TTheme;
  const Dir: string);

// ===========================================================================
// Internal drawing — exposed for advanced use
// ===========================================================================

/// <summary>
///   Low-level chord cell drawing procedure.  Appends SVG element strings to
///   an existing TStringList without wrapping them in an &lt;svg&gt; element.
///   Useful for embedding multiple chords into a custom SVG canvas.
/// </summary>
/// <remarks>
///   All coordinates are computed in the native CELL_W × CELL_H space and
///   then transformed by (OX, OY, Scale) before output.
///   The caller is responsible for providing the surrounding &lt;svg&gt; element
///   and background rectangle.
/// </remarks>
/// <param name="Lines">Target string list; SVG element strings are appended.</param>
/// <param name="ChordName">Display name rendered above the diagram.</param>
/// <param name="Frets">Fret values for each string.</param>
/// <param name="Theme">Colour theme.</param>
/// <param name="OX">X offset in pixels of the cell's top-left corner on the canvas.</param>
/// <param name="OY">Y offset in pixels of the cell's top-left corner on the canvas.</param>
/// <param name="Scale">
///   Uniform scale factor applied to all coordinates and sizes.
///   1.0 = native size; values below 1.0 shrink the diagram.
/// </param>
/// <param name="NameFontSize">Font size in pixels for the chord name text.</param>
/// <param name="LblFontSize">Font size in pixels for the fret-position label.</param>
procedure DrawChordCell(Lines: TStringList;
  const ChordName: string;
  const Frets: TChordFrets;
  const Theme: TTheme;
  OX, OY: Integer;
  Scale: Double;
  NameFontSize, LblFontSize: Integer);

// ===========================================================================
implementation
// ===========================================================================

// ---------------------------------------------------------------------------
// Internal geometry helpers (not exposed)
// ---------------------------------------------------------------------------

function EscapeXML(const S: string): string;
begin
  Result := S;
  Result := StringReplace(Result, '&',  '&amp;',  [rfReplaceAll]);
  Result := StringReplace(Result, '<',  '&lt;',   [rfReplaceAll]);
  Result := StringReplace(Result, '>',  '&gt;',   [rfReplaceAll]);
  Result := StringReplace(Result, '"',  '&quot;', [rfReplaceAll]);
end;

function F2(v: Double): string;
begin
  Result := Format('%.2f', [v]);
end;

function MinFret(const Frets: TChordFrets): Integer;
var i, v: Integer;
begin
  Result := 999;
  for i := 0 to CS_NUM_STRINGS - 1 do
  begin
    v := Frets[i];
    if v > 0 then if v < Result then Result := v;
  end;
  if Result = 999 then Result := 0;
end;

function WindowStart(const Frets: TChordFrets): Integer;
var mn, mx, i, v: Integer;
begin
  mn := MinFret(Frets);
  if mn = 0 then begin Result := 1; Exit; end;
  mx := 0;
  for i := 0 to CS_NUM_STRINGS - 1 do
  begin
    v := Frets[i];
    if v > mx then mx := v;
  end;
  if mx <= CS_FRETS_SHOWN then Result := 1 else Result := mn;
end;

function BarreFret(const Frets: TChordFrets; WinStart: Integer): Integer;
var i, count: Integer;
begin
  Result := 0;
  if WinStart = 0 then Exit;
  count := 0;
  for i := 0 to CS_NUM_STRINGS - 1 do
    if Frets[i] = WinStart then Inc(count);
  if count >= 2 then Result := WinStart;
end;

procedure BarreRange(const Frets: TChordFrets; BarFret: Integer;
  out First, Last: Integer);
var i: Integer;
begin
  First := -1; Last := -1;
  for i := 0 to CS_NUM_STRINGS - 1 do
    if Frets[i] = BarFret then
    begin
      if First = -1 then First := i;
      Last := i;
    end;
end;

function SplitDirective(const Line: string; out Key, Value: string): Boolean;
var ColonPos, HashPos: Integer;
begin
  ColonPos := Pos(':', Line);
  Result   := ColonPos > 0;
  if Result then
  begin
    Key   := LowerCase(Trim(Copy(Line, 1, ColonPos - 1)));
    Value := Trim(Copy(Line, ColonPos + 1, MaxInt));
    HashPos := Pos('#', Value);
    if HashPos > 0 then Value := Trim(Copy(Value, 1, HashPos - 1));
  end;
end;

function ParseChordLine(const Line: string; out Entry: TChordEntry): Boolean;
var
  SpPos, HashPos: Integer;
  FretStr: string;
begin
  Result := False;
  SpPos := 1;
  while (SpPos <= Length(Line)) and not (Line[SpPos] in [' ', #9]) do Inc(SpPos);
  if SpPos > Length(Line) then Exit;
  Entry.Name := Trim(Copy(Line, 1, SpPos - 1));
  FretStr    := Trim(Copy(Line, SpPos + 1, MaxInt));
  HashPos    := Pos('#', FretStr);
  if HashPos > 0 then FretStr := Trim(Copy(FretStr, 1, HashPos - 1));
  Result := ParseFrets(FretStr, Entry.Frets);
end;

// ---------------------------------------------------------------------------
// Public: ParseFrets
// ---------------------------------------------------------------------------

function ParseFrets(const S: string; out Frets: TChordFrets): Boolean;
var
  Parts: TStringArray;
  i: Integer;
  Token: string;
  TmpInt: LongInt;
begin
  Result := False;
  Parts := S.Split([' ', #9], TStringSplitOptions.ExcludeEmpty);
  if Length(Parts) <> CS_NUM_STRINGS then Exit;
  for i := 0 to CS_NUM_STRINGS - 1 do
  begin
    Token := LowerCase(Trim(Parts[i]));
    if (Token = 'x') or (Token = '-') then
      Frets[i] := -1
    else
    begin
      if not TryStrToInt(Token, TmpInt) then Exit;
      if (TmpInt < 0) or (TmpInt > 24) then Exit;
      Frets[i] := TmpInt;
    end;
  end;
  Result := True;
end;

// ---------------------------------------------------------------------------
// Public: ParseChordArg
// ---------------------------------------------------------------------------

function ParseChordArg(const S: string; out Entry: TChordEntry): Boolean;
var
  ColonPos: Integer;
  FretStr: string;
begin
  Result   := False;
  ColonPos := Pos(':', S);
  if ColonPos < 1 then Exit;
  Entry.Name := Trim(Copy(S, 1, ColonPos - 1));
  FretStr    := Trim(Copy(S, ColonPos + 1, MaxInt));
  Result     := ParseFrets(FretStr, Entry.Frets);
end;

// ---------------------------------------------------------------------------
// Public: ParseInputFile
// ---------------------------------------------------------------------------

function ParseInputFile(const Path: string;
  out Pages: TPageList;
  out FileSettings: TFileSettings): Boolean;
var
  Lines: TStringList;
  Line, Trimmed, Key, Value: string;
  i, k: Integer;
  Entry: TChordEntry;
  CurrentChords: TChordList;
  CurrentTitle: string;
  IsDirective: Boolean;
begin
  Result := False;
  FileSettings.ThemeOverride       := '';
  FileSettings.OrientationOverride := '';
  FileSettings.Title               := '';
  FileSettings.Subtitle            := '';

  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(Path);
    except
      on E: Exception do
      begin
        WriteLn(StdErr, 'Cannot read "', Path, '": ', E.Message);
        Exit;
      end;
    end;

    SetLength(Pages, 0);
    SetLength(CurrentChords, 0);
    CurrentTitle := '';

    for i := 0 to Lines.Count - 1 do
    begin
      Line    := Lines[i];
      Trimmed := Trim(Line);
      if (Trimmed = '') or (Trimmed[1] = '#') then Continue;

      // Page break: '---' or '--- Optional Title'
      if (Length(Trimmed) >= 3) and (Copy(Trimmed, 1, 3) = '---') then
      begin
        if Length(CurrentChords) > 0 then
        begin
          SetLength(Pages, Length(Pages) + 1);
          Pages[High(Pages)].Chords        := CurrentChords;
          Pages[High(Pages)].TitleOverride := CurrentTitle;
          SetLength(CurrentChords, 0);
        end;
        CurrentTitle := Trim(Copy(Trimmed, 4, MaxInt));
        Continue;
      end;

      // Directive line
      if SplitDirective(Trimmed, Key, Value) and (Key <> '') and
         not (Key[1] in ['0'..'9']) then
      begin
        IsDirective := True;
        for k := 1 to Length(Key) do
          if not (Key[k] in ['a'..'z','_']) then
          begin IsDirective := False; Break; end;
        if IsDirective then
        begin
          if      Key = 'theme'       then FileSettings.ThemeOverride       := LowerCase(Value)
          else if Key = 'orientation' then FileSettings.OrientationOverride := LowerCase(Value)
          else if Key = 'title'       then FileSettings.Title               := Value
          else if Key = 'subtitle'    then FileSettings.Subtitle            := Value;
          Continue;
        end;
      end;

      // Chord line
      if ParseChordLine(Trimmed, Entry) then
      begin
        SetLength(CurrentChords, Length(CurrentChords) + 1);
        CurrentChords[High(CurrentChords)] := Entry;
      end
      else
        WriteLn(StdErr, 'Warning: skipping line: ', Trimmed);
    end;

    if Length(CurrentChords) > 0 then
    begin
      SetLength(Pages, Length(Pages) + 1);
      Pages[High(Pages)].Chords        := CurrentChords;
      Pages[High(Pages)].TitleOverride := CurrentTitle;
    end;

    Result := True;
  finally
    Lines.Free;
  end;
end;

// ---------------------------------------------------------------------------
// Public: ThemeFromName
// ---------------------------------------------------------------------------

function ThemeFromName(const Name: string): TTheme;
begin
  case LowerCase(Name) of
    'light': Result := THEME_LIGHT;
    'bw'   : Result := THEME_BW;
  else
    Result := THEME_DARK;
  end;
end;

// ---------------------------------------------------------------------------
// Public: SafeFilename
// ---------------------------------------------------------------------------

function SafeFilename(const S: string): string;
var i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if not (Result[i] in ['A'..'Z','a'..'z','0'..'9','-','_','#']) then
      Result[i] := '_';
end;

// ---------------------------------------------------------------------------
// Public: EnsureTrailingSep
// ---------------------------------------------------------------------------

function EnsureTrailingSep(const Dir: string): string;
begin
  Result := Dir;
  if (Result <> '') and (Result[Length(Result)] <> DirectorySeparator) then
    Result := Result + DirectorySeparator;
end;

// ---------------------------------------------------------------------------
// Public: WriteToFile
// ---------------------------------------------------------------------------

procedure WriteToFile(const SVGText, Path: string);
var F: TextFile;
begin
  AssignFile(F, Path);
  try
    Rewrite(F);
    Write(F, SVGText);
    CloseFile(F);
    WriteLn(StdErr, 'Written: ', Path);
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'Error writing "', Path, '": ', E.Message);
      Halt(3);
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Public: ChordsPerPage
// ---------------------------------------------------------------------------

function ChordsPerPage(IsLandscape: Boolean): Integer;
begin
  if IsLandscape then
    Result := CS_LANDSCAPE_COLS * CS_LANDSCAPE_ROWS
  else
    Result := CS_PORTRAIT_COLS * CS_PORTRAIT_ROWS;
end;

// ---------------------------------------------------------------------------
// Public: DrawChordCell
// ---------------------------------------------------------------------------

procedure DrawChordCell(Lines: TStringList;
  const ChordName: string;
  const Frets: TChordFrets;
  const Theme: TTheme;
  OX, OY: Integer;
  Scale: Double;
  NameFontSize, LblFontSize: Integer);

  procedure Add(const S: string); begin Lines.Add(S); end;
  function TX(x: Integer): string; begin Result := F2(OX + x * Scale); end;
  function TY(y: Integer): string; begin Result := F2(OY + y * Scale); end;
  function TS(v: Double):  string; begin Result := F2(v * Scale); end;
  function StrX(s: Integer): Integer; begin Result := CS_PAD_LEFT + s * CS_STR_SPC; end;
  function FretY(f: Integer): Integer; begin Result := CS_PAD_TOP  + f * CS_FRET_SPC; end;
  function DotY(f: Integer):  Integer; begin Result := FretY(f-1) + CS_FRET_SPC div 2; end;

var
  WinStart, BF, BF1, BF2: Integer;
  showNut: Boolean;
  i, f, fv, rel: Integer;
  cx, cy, bx1, bx2, bcy, bHalf, StringTop: Integer;
  GridW: Integer;
begin
  WinStart := WindowStart(Frets);
  showNut  := (WinStart = 1);
  BF       := BarreFret(Frets, WinStart);
  BarreRange(Frets, BF, BF1, BF2);
  GridW    := (CS_NUM_STRINGS - 1) * CS_STR_SPC;

  // Chord name
  Add(Format('  <text font-family="Georgia,serif" font-size="%d"' +
    ' font-weight="bold" fill="%s" text-anchor="middle"' +
    ' dominant-baseline="middle" x="%s" y="%s">%s</text>',
    [NameFontSize, Theme.ChordName,
     TX(CS_PAD_LEFT + GridW div 2), TY(CS_PAD_TOP div 3),
     EscapeXML(ChordName)]));

  // Fret position label
  if (not showNut) and (WinStart > 1) then
    Add(Format('  <text font-family="monospace" font-size="%d" fill="%s"' +
      ' text-anchor="end" dominant-baseline="middle" x="%s" y="%s">%dfr</text>',
      [LblFontSize, Theme.FretLbl,
       TX(CS_PAD_LEFT - 4), TY(FretY(0) + CS_FRET_SPC div 2), WinStart]));

  // Nut rectangle — spans exactly first to last string
  if showNut then
    Add(Format('  <rect fill="%s" x="%s" y="%s" width="%s" height="%s"/>',
      [Theme.Nut,
       TX(StrX(0)), TY(FretY(0) - CS_NUT_H),
       TS(GridW), TS(CS_NUT_H)]));

  // Fret lines
  for f := 0 to CS_FRETS_SHOWN do
  begin
    if (f = 0) and showNut then Continue;
    Add(Format('  <line stroke="%s" stroke-width="%s"' +
      ' x1="%s" y1="%s" x2="%s" y2="%s"/>',
      [Theme.Fret, TS(1),
       TX(StrX(0)),               TY(FretY(f)),
       TX(StrX(CS_NUM_STRINGS-1)), TY(FretY(f))]));
  end;

  // String lines
  // Outer strings (first and last) pierce the full nut height to cap its ends.
  // Inner strings start at the nut's bottom edge to avoid overlap.
  StringTop := IfThen(showNut, FretY(0) - CS_NUT_H, FretY(0));
  for i := 0 to CS_NUM_STRINGS - 1 do
  begin
    if showNut and (i > 0) and (i < CS_NUM_STRINGS - 1) then
      Add(Format('  <line stroke="%s" stroke-width="%s"' +
        ' x1="%s" y1="%s" x2="%s" y2="%s"/>',
        [Theme.Str, TS(1.5),
         TX(StrX(i)), TY(FretY(0)),
         TX(StrX(i)), TY(FretY(CS_FRETS_SHOWN))]))
    else
      Add(Format('  <line stroke="%s" stroke-width="%s"' +
        ' x1="%s" y1="%s" x2="%s" y2="%s"/>',
        [Theme.Str, TS(1.5),
         TX(StrX(i)), TY(StringTop),
         TX(StrX(i)), TY(FretY(CS_FRETS_SHOWN))]));
  end;

  // Barre pill
  if BF > 0 then
  begin
    bx1   := StrX(BF1);
    bx2   := StrX(BF2);
    bcy   := DotY(BF - WinStart + 1);
    bHalf := CS_BARRE_H div 2;
    Add(Format('  <rect fill="%s" rx="%s" ry="%s"' +
      ' x="%s" y="%s" width="%s" height="%s"/>',
      [Theme.Dot, TS(bHalf), TS(bHalf),
       TX(bx1 - CS_DOT_R), TY(bcy - bHalf),
       TS((bx2 - bx1) + CS_DOT_R * 2), TS(CS_BARRE_H)]));
  end;

  // Per-string markers
  for i := 0 to CS_NUM_STRINGS - 1 do
  begin
    fv := Frets[i];
    cx := StrX(i);
    if fv = -1 then
    begin
      cy := FretY(0) - CS_MARKER_OFF;
      Add(Format('  <line stroke="%s" stroke-width="%s" stroke-linecap="round"' +
        ' x1="%s" y1="%s" x2="%s" y2="%s"/>',
        [Theme.Mute, TS(2.5),
         TX(cx-CS_MUTE_SZ), TY(cy-CS_MUTE_SZ),
         TX(cx+CS_MUTE_SZ), TY(cy+CS_MUTE_SZ)]));
      Add(Format('  <line stroke="%s" stroke-width="%s" stroke-linecap="round"' +
        ' x1="%s" y1="%s" x2="%s" y2="%s"/>',
        [Theme.Mute, TS(2.5),
         TX(cx+CS_MUTE_SZ), TY(cy-CS_MUTE_SZ),
         TX(cx-CS_MUTE_SZ), TY(cy+CS_MUTE_SZ)]));
    end
    else if fv = 0 then
    begin
      cy := FretY(0) - CS_MARKER_OFF;
      Add(Format('  <circle fill="none" stroke="%s" stroke-width="%s"' +
        ' cx="%s" cy="%s" r="%s"/>',
        [Theme.Open, TS(2), TX(cx), TY(cy), TS(CS_OPEN_R)]));
    end
    else
    begin
      rel := fv - WinStart + 1;
      if (rel >= 1) and (rel <= CS_FRETS_SHOWN) then
        if (fv <> BF) or (i < BF1) or (i > BF2) then
          Add(Format('  <circle fill="%s" cx="%s" cy="%s" r="%s"/>',
            [Theme.Dot, TX(cx), TY(DotY(rel)), TS(CS_DOT_R)]));
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Public: ChordToSVG
// ---------------------------------------------------------------------------

function ChordToSVG(const ChordName: string;
  const Frets: TChordFrets;
  const Theme: TTheme): string;
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('<?xml version="1.0" encoding="UTF-8"?>');
    Lines.Add(Format('<svg xmlns="http://www.w3.org/2000/svg"' +
      ' width="%d" height="%d" viewBox="0 0 %d %d">',
      [CS_CELL_W, CS_CELL_H, CS_CELL_W, CS_CELL_H]));
    Lines.Add(Format('  <rect fill="%s" width="%d" height="%d"/>',
      [Theme.Background, CS_CELL_W, CS_CELL_H]));
    DrawChordCell(Lines, ChordName, Frets, Theme, 0, 0, 1.0, 30, 14);
    Lines.Add('</svg>');
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

// ---------------------------------------------------------------------------
// Public: ChordSheetToSVG
// ---------------------------------------------------------------------------

function ChordSheetToSVG(const Chords: TChordList;
  const Theme: TTheme;
  PageW, PageH: Integer;
  const Title, Subtitle: string;
  PageNum, PageCount: Integer): string;
var
  Lines: TStringList;
  AvailW, AvailH: Integer;
  GridCols, GridRows: Integer;
  Scale: Double;
  CellW, CellH, GapX, GapY: Integer;
  OX, OY, HeaderH: Integer;
  NameFS, LblFS: Integer;
  Col, Row, Idx, N: Integer;
  EffSubtitle, CentreX: string;
  TitleY, SubY: Integer;
begin
  Lines := TStringList.Create;
  try
    N := Length(Chords);
    if N = 0 then begin Result := ''; Exit; end;

    if PageW > PageH then
    begin GridCols := CS_LANDSCAPE_COLS; GridRows := CS_LANDSCAPE_ROWS; end
    else
    begin GridCols := CS_PORTRAIT_COLS;  GridRows := CS_PORTRAIT_ROWS;  end;

    EffSubtitle := Subtitle;
    if PageCount > 1 then
    begin
      if EffSubtitle <> '' then
        EffSubtitle := Format('%s  (%d of %d)', [EffSubtitle, PageNum, PageCount])
      else
        EffSubtitle := Format('Page %d of %d', [PageNum, PageCount]);
    end;

    if Title <> '' then
      HeaderH := CS_HEADER_H_TITLE
    else if EffSubtitle <> '' then
      HeaderH := CS_HEADER_H_SUBTITLE
    else
      HeaderH := 0;

    AvailW := PageW - 2 * CS_PAGE_MARGIN;
    AvailH := PageH - 2 * CS_PAGE_MARGIN - HeaderH;

    Scale  := Min(AvailW / (GridCols * CS_CELL_W),
                  AvailH / (GridRows * CS_CELL_H));
    if Scale > 1.0 then Scale := 1.0;

    CellW  := Round(CS_CELL_W * Scale);
    CellH  := Round(CS_CELL_H * Scale);
    GapX   := IfThen(GridCols > 1,
                     (AvailW - GridCols * CellW) div (GridCols - 1), 0);
    GapY   := IfThen(GridRows > 1,
                     (AvailH - GridRows * CellH) div (GridRows - 1), 0);
    NameFS := Max(8, Round(30 * Scale));
    LblFS  := Max(6, Round(14 * Scale));

    Lines.Add('<?xml version="1.0" encoding="UTF-8"?>');
    Lines.Add(Format('<svg xmlns="http://www.w3.org/2000/svg"' +
      ' width="%d" height="%d" viewBox="0 0 %d %d">',
      [PageW, PageH, PageW, PageH]));
    Lines.Add(Format('  <rect fill="%s" width="%d" height="%d"/>',
      [Theme.Background, PageW, PageH]));

    CentreX := IntToStr(PageW div 2);

    if Title <> '' then
    begin
      TitleY := CS_PAGE_MARGIN + CS_TITLE_FONT_SIZE;
      Lines.Add(Format('  <text font-family="Georgia,serif" font-size="%d"' +
        ' font-weight="bold" fill="%s" text-anchor="middle"' +
        ' x="%s" y="%d">%s</text>',
        [CS_TITLE_FONT_SIZE, Theme.TitleText,
         CentreX, TitleY, EscapeXML(Title)]));
      if EffSubtitle <> '' then
      begin
        SubY := TitleY + CS_TITLE_FONT_SIZE + 4;
        Lines.Add(Format('  <text font-family="Georgia,serif" font-size="%d"' +
          ' font-style="italic" fill="%s" text-anchor="middle"' +
          ' x="%s" y="%d">%s</text>',
          [CS_SUBTITLE_FONT_SIZE, Theme.SubtitleText,
           CentreX, SubY, EscapeXML(EffSubtitle)]));
      end;
    end
    else if EffSubtitle <> '' then
    begin
      SubY := CS_PAGE_MARGIN + CS_SUBTITLE_FONT_SIZE + 4;
      Lines.Add(Format('  <text font-family="Georgia,serif" font-size="%d"' +
        ' font-style="italic" fill="%s" text-anchor="middle"' +
        ' x="%s" y="%d">%s</text>',
        [CS_SUBTITLE_FONT_SIZE, Theme.SubtitleText,
         CentreX, SubY, EscapeXML(EffSubtitle)]));
    end;

    Idx := 0;
    for Row := 0 to GridRows - 1 do
    begin
      for Col := 0 to GridCols - 1 do
      begin
        if Idx >= N then Break;
        OX := CS_PAGE_MARGIN + Col * (CellW + GapX);
        OY := CS_PAGE_MARGIN + HeaderH + Row * (CellH + GapY);
        DrawChordCell(Lines,
          Chords[Idx].Name, Chords[Idx].Frets,
          Theme, OX, OY, Scale, NameFS, LblFS);
        Inc(Idx);
      end;
    end;

    Lines.Add('</svg>');
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

// ---------------------------------------------------------------------------
// Public: WritePagesOutput
// ---------------------------------------------------------------------------

procedure WritePagesOutput(const Pages: TPageList;
  const Theme: TTheme;
  PageW, PageH: Integer;
  const Stem, GlobalTitle, GlobalSubtitle: string);
var
  i: Integer;
  Path, SVGText, PageTitle: string;
begin
  if Length(Pages) = 0 then begin WriteLn(StdErr, 'No pages to write.'); Exit; end;
  for i := 0 to High(Pages) do
  begin
    if Pages[i].TitleOverride <> '' then
      PageTitle := Pages[i].TitleOverride
    else
      PageTitle := GlobalTitle;
    Path    := Format('%s_%d.svg', [Stem, i + 1]);
    SVGText := ChordSheetToSVG(Pages[i].Chords, Theme, PageW, PageH,
                               PageTitle, GlobalSubtitle, i + 1, Length(Pages));
    if SVGText <> '' then WriteToFile(SVGText, Path);
  end;
end;

// ---------------------------------------------------------------------------
// Public: WriteIndividualOutput
// ---------------------------------------------------------------------------

procedure WriteIndividualOutput(const Pages: TPageList;
  const Theme: TTheme;
  const Dir: string);
var
  p, i, j, Existing: Integer;
  Entry: TChordEntry;
  SafeName, Path, SVGText, OutDir: string;
  NameCount: array of record N: string; Count: Integer; end;
begin
  OutDir := EnsureTrailingSep(Dir);
  SetLength(NameCount, 0);
  for p := 0 to High(Pages) do
    for i := 0 to High(Pages[p].Chords) do
    begin
      Entry    := Pages[p].Chords[i];
      SafeName := SafeFilename(Entry.Name);
      Existing := -1;
      for j := 0 to High(NameCount) do
        if NameCount[j].N = SafeName then begin Existing := j; Break; end;
      if Existing = -1 then
      begin
        SetLength(NameCount, Length(NameCount) + 1);
        NameCount[High(NameCount)].N     := SafeName;
        NameCount[High(NameCount)].Count := 1;
        Path := OutDir + SafeName + '.svg';
      end
      else
      begin
        Inc(NameCount[Existing].Count);
        Path := Format('%s%s_%d.svg',
                       [OutDir, SafeName, NameCount[Existing].Count]);
      end;
      SVGText := ChordToSVG(Entry.Name, Entry.Frets, Theme);
      WriteToFile(SVGText, Path);
    end;
end;

end.
