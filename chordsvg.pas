program ChordSVG;

{
  chordsvg — Command-line interface for the ChordSVGLib library.

  This program is a thin wrapper around ChordSVGLib.  All rendering logic
  lives in that unit; this file handles only argument parsing and output routing.

  ── Single chord ─────────────────────────────────────────────────────────────
    chordsvg "C" "x 3 2 0 1 0" [out.svg] [--dark|--light|--bw]

  ── Sheet (inline chord list) ────────────────────────────────────────────────
    chordsvg --sheet [--portrait|--landscape] [--dark|--light|--bw] \
             [--title "My Sheet"] [--subtitle "Key of C"] [out.svg] \
             "C:x 3 2 0 1 0" "Am:x 0 2 2 1 0" "F:1 1 2 3 3 1" ...

  ── Input file modes ─────────────────────────────────────────────────────────
    chordsvg --input chords.txt --pages    [stem]  [--dark|--light|--bw] [--portrait|--landscape]
    chordsvg --input chords.txt --individual [dir/] [--dark|--light|--bw]

    --pages       One SVG per page  → stem_1.svg, stem_2.svg ...  (default stem: "page")
    --individual  One SVG per chord → dir/ChordName.svg

  ── Input file format (.txt) ─────────────────────────────────────────────────
    # comment
    title: Common Guitar Chords
    subtitle: Open positions
    theme: bw                    # dark | light | bw
    orientation: portrait        # portrait | landscape

    C        x 3 2 0 1 0
    Am       x 0 2 2 1 0

    --- Minor Chords             # page break; optional text becomes that page's title
    Dm       x x 0 2 3 1
    Em       0 2 2 0 0 0

  ── Sheet layout ─────────────────────────────────────────────────────────────
    Portrait  : 3 × 3 (9 chords per page)
    Landscape : 4 × 2 (8 chords per page)

  ── Flags ────────────────────────────────────────────────────────────────────
    --dark / --light / --bw        theme (default: --dark)
    --portrait / --landscape       orientation (default: portrait)
    --title    "text"              page title
    --subtitle "text"              page subtitle
    --input    <file>              read chords from a text file
    --pages    [stem]              one SVG per page (default stem: "page")
    --individual [dir/]            one SVG per chord
}

{$mode objfpc}{$H+}

uses
  SysUtils, StrUtils, Math, Classes,
  ChordSVGLib;

// ---------------------------------------------------------------------------

procedure PrintUsage;
begin
  WriteLn('Single chord:');
  WriteLn('  chordsvg "C" "x 3 2 0 1 0" [out.svg] [--dark|--light|--bw]');
  WriteLn('');
  WriteLn('Sheet (inline):');
  WriteLn('  chordsvg --sheet [--portrait|--landscape] [--dark|--light|--bw]');
  WriteLn('           [--title "Title"] [--subtitle "Subtitle"] [out.svg]');
  WriteLn('           "C:x 3 2 0 1 0" "Am:x 0 2 2 1 0" ...');
  WriteLn('');
  WriteLn('From input file:');
  WriteLn('  chordsvg --input chords.txt --pages    [stem]  [options]');
  WriteLn('  chordsvg --input chords.txt --individual [dir/] [options]');
  WriteLn('');
  WriteLn('Input file format:');
  WriteLn('  # comment');
  WriteLn('  title: My Sheet');
  WriteLn('  subtitle: Open positions');
  WriteLn('  theme: dark            # dark | light | bw');
  WriteLn('  orientation: portrait  # portrait | landscape');
  WriteLn('  C        x 3 2 0 1 0');
  WriteLn('  Am       x 0 2 2 1 0');
  WriteLn('  ---                    # page break');
  WriteLn('  --- Minor Chords       # page break with title override');
  WriteLn('  Dm       x x 0 2 3 1');
  WriteLn('');
  WriteLn('Flags:');
  WriteLn('  --dark / --light / --bw        theme (default: --dark)');
  WriteLn('  --portrait / --landscape       orientation (default: portrait)');
  WriteLn('  --title    "text"              page title');
  WriteLn('  --subtitle "text"              subtitle / section label');
  WriteLn('  --input    <file>              read chords from text file');
  WriteLn('  --pages    [stem]              one SVG per page (default stem: page)');
  WriteLn('  --individual [dir/]            one SVG per chord');
  WriteLn('');
  WriteLn('Grid: portrait = 3x3 (9 chords), landscape = 4x2 (8 chords)');
end;

procedure WriteOutput(const SVGText, OutFile: string);
begin
  if OutFile <> '' then WriteToFile(SVGText, OutFile)
  else Write(SVGText);
end;

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

var
  Theme       : TTheme;
  OutFile     : string;
  SheetMode   : Boolean;
  InputMode   : Boolean;
  PagesMode   : Boolean;
  IndivMode   : Boolean;
  Landscape   : Boolean;
  Chords      : TChordList;
  Entry       : TChordEntry;
  Frets       : TChordFrets;
  SVGText     : string;
  i           : Integer;
  Arg, ArgL   : string;
  PageW, PageH: Integer;
  InputFile   : string;
  PageStem    : string;
  IndivDir    : string;
  Pages       : TPageList;
  FileSettings: TFileSettings;
  GlobalTitle : string;
  GlobalSub   : string;
  NextArg     : string;
  PosArgs     : TStringArray;

begin
  if ParamCount < 1 then begin PrintUsage; Halt(1); end;

  Theme       := THEME_DARK;
  OutFile     := '';
  SheetMode   := False;
  InputMode   := False;
  PagesMode   := False;
  IndivMode   := False;
  Landscape   := False;
  InputFile   := '';
  PageStem    := 'page';
  IndivDir    := '';
  GlobalTitle := '';
  GlobalSub   := '';
  SetLength(Chords, 0);

  i := 1;
  while i <= ParamCount do
  begin
    Arg  := ParamStr(i);
    ArgL := LowerCase(Arg);

    if    ArgL = '--sheet'      then SheetMode := True
    else if ArgL = '--dark'     then Theme     := THEME_DARK
    else if ArgL = '--light'    then Theme     := THEME_LIGHT
    else if ArgL = '--bw'       then Theme     := THEME_BW
    else if ArgL = '--portrait'    then Landscape := False
    else if ArgL = '--landscape'   then Landscape := True
    else if ArgL = '--title' then
    begin
      if i < ParamCount then begin Inc(i); GlobalTitle := ParamStr(i); end;
    end
    else if ArgL = '--subtitle' then
    begin
      if i < ParamCount then begin Inc(i); GlobalSub := ParamStr(i); end;
    end
    else if ArgL = '--pages' then
    begin
      PagesMode := True;
      if i < ParamCount then
      begin
        NextArg := ParamStr(i + 1);
        if (NextArg[1] <> '-') and
           (LowerCase(Copy(NextArg, Max(1, Length(NextArg)-3), 4)) <> '.svg') then
        begin PageStem := NextArg; Inc(i); end;
      end;
    end
    else if ArgL = '--individual' then
    begin
      IndivMode := True;
      if i < ParamCount then
      begin
        NextArg := ParamStr(i + 1);
        if (NextArg[1] <> '-') and
           (LowerCase(Copy(NextArg, Max(1, Length(NextArg)-3), 4)) <> '.svg') then
        begin IndivDir := EnsureTrailingSep(NextArg); Inc(i); end;
      end;
    end
    else if ArgL = '--input' then
    begin
      InputMode := True;
      if i < ParamCount then begin Inc(i); InputFile := ParamStr(i); end
      else begin WriteLn(StdErr, 'Error: --input requires a filename.'); Halt(1); end;
    end
    else if (Length(Arg) > 4) and
            (LowerCase(Copy(Arg, Length(Arg)-3, 4)) = '.svg') then
      OutFile := Arg
    else if SheetMode and (Pos(':', Arg) > 0) then
    begin
      if ParseChordArg(Arg, Entry) then
      begin
        SetLength(Chords, Length(Chords) + 1);
        Chords[High(Chords)] := Entry;
      end
      else
        WriteLn(StdErr, 'Warning: skipping malformed chord arg: ', Arg);
    end;

    Inc(i);
  end;

  if Landscape then
  begin PageW := CS_PAGE_LANDSCAPE_W; PageH := CS_PAGE_LANDSCAPE_H; end
  else
  begin PageW := CS_PAGE_PORTRAIT_W;  PageH := CS_PAGE_PORTRAIT_H;  end;

  // ══ Input file mode ═══════════════════════════════════════════════════════
  if InputMode then
  begin
    if InputFile = '' then
    begin WriteLn(StdErr, 'Error: --input requires a filename.'); Halt(1); end;
    if not (PagesMode or IndivMode) then
    begin WriteLn(StdErr, 'Error: --input requires --pages or --individual.'); Halt(1); end;

    if not ParseInputFile(InputFile, Pages, FileSettings) then Halt(2);

    if FileSettings.ThemeOverride <> '' then
      Theme := ThemeFromName(FileSettings.ThemeOverride);
    if FileSettings.OrientationOverride = 'landscape' then
    begin PageW := CS_PAGE_LANDSCAPE_W; PageH := CS_PAGE_LANDSCAPE_H; end
    else if FileSettings.OrientationOverride = 'portrait' then
    begin PageW := CS_PAGE_PORTRAIT_W;  PageH := CS_PAGE_PORTRAIT_H;  end;

    if (GlobalTitle = '') and (FileSettings.Title <> '') then
      GlobalTitle := FileSettings.Title;
    if (GlobalSub = '') and (FileSettings.Subtitle <> '') then
      GlobalSub := FileSettings.Subtitle;

    if Length(Pages) = 0 then
    begin WriteLn(StdErr, 'Error: no chords found in "', InputFile, '".'); Halt(2); end;

    if PagesMode then
      WritePagesOutput(Pages, Theme, PageW, PageH, PageStem, GlobalTitle, GlobalSub);
    if IndivMode then
      WriteIndividualOutput(Pages, Theme, IndivDir);
    Halt(0);
  end;

  // ══ Inline sheet mode ═════════════════════════════════════════════════════
  if SheetMode then
  begin
    if Length(Chords) = 0 then
    begin
      WriteLn(StdErr, 'Error: --sheet requires at least one "Name:frets" argument.');
      Halt(2);
    end;
    SVGText := ChordSheetToSVG(Chords, Theme, PageW, PageH,
                               GlobalTitle, GlobalSub, 1, 1);
    WriteOutput(SVGText, OutFile);
    Halt(0);
  end;

  // ══ Single-chord mode ═════════════════════════════════════════════════════
  if ParamCount < 2 then begin PrintUsage; Halt(1); end;

  SetLength(PosArgs, 0);
  for i := 1 to ParamCount do
  begin
    Arg := ParamStr(i);
    if Arg[1] = '-' then Continue;
    if (Length(Arg) > 4) and
       (LowerCase(Copy(Arg, Length(Arg)-3, 4)) = '.svg') then Continue;
    SetLength(PosArgs, Length(PosArgs) + 1);
    PosArgs[High(PosArgs)] := Arg;
  end;

  if Length(PosArgs) < 2 then
  begin WriteLn(StdErr, 'Error: need chord name and fret string.'); Halt(1); end;

  if not ParseFrets(PosArgs[1], Frets) then
  begin WriteLn(StdErr, 'Error: invalid fret string "', PosArgs[1], '"'); Halt(2); end;

  SVGText := ChordToSVG(PosArgs[0], Frets, Theme);
  WriteOutput(SVGText, OutFile);
end.
