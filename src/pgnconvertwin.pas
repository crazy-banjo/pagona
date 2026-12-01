// Pagona - a database client for MySQL, PostgreSQL, Oracle and SQL Server
// Copyright (C) 2026 Randy Morrow
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License as published by the Free
// Software Foundation, either version 3 of the License, or (at your option)
// any later version. It is distributed WITHOUT ANY WARRANTY; see the file
// LICENSE for details.

unit pgnConvertWin;

{ The Oracle/PostgreSQL Compatibility window:

    [rules found]  | Original SQL (edit here) | Converted SQL (read-only)  Format: [profile v]
    ------------------------------------------------------------------
    What was done (log)
    [Export HTML...] [Export CSV...]
    Oracle (from): [connection v] PROD   PostgreSQL (to): [connection v] TEST   [Run Both and Compare]
    SAME: 5 rows from each, the same rows.
    [Oracle grid, first 100 rows]   |   [PostgreSQL grid, first 100 rows]
    [Copy Converted SQL] [Save Converted SQL As...] [Copy Original SQL]     [Close]

  The Original SQL can be edited here (the editor's own keys: undo, comment
  and uncomment as the keymap has them, Find); the Converted SQL is the
  converter's alone and follows a moment after typing stops. The rules
  found are listed again for what the SQL then holds, ticks kept. Ticks
  start fresh each time the window opens. Run Both and
  Compare runs the original on Oracle and the converted SQL on PostgreSQL
  (SELECT only) and compares the rows, ignoring their order and leveling
  what the two engines show differently (numbers by value, dates and times
  in one form, empty text as NULL, trailing spaces). A row with no match on
  the other side is marked ≠. Without an Oracle connection the converted
  SQL still runs on PostgreSQL. The editor tab is never changed: Copy, or
  Save As a new file (never over the file the tab has open). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Dialogs, Math, LCLType, StrUtils, Clipbrd,
  SynEdit, SynHighlighterSQL, pgnTypes, pgnAdapter, pgnQueryThread, pgnTheme, pgnSqlSplit, pgnResultGrid,
  pgnOracleConvert, pgnConvertReport, pgnSqlFormat, pgnFormatProfiles, pgnFormatDlg, pgnEditCmds, pgnKeymap,
  SynEditTypes;

type
  { Converts the reviewed SQL as AJob says: the text to show (formatted). }
  TpgnConvertFunc = function(AJob: TpgnConvJob): string of object;

  TpgnBusyFunc = function: Boolean of object;

  { Tells the converter the Original SQL as it stands in the window. }
  TpgnSetSourceProc = procedure(const AText: string) of object;

  { Sets the format profile the converted SQL is laid out with. }
  TpgnSetFormatProc = procedure(const AOpt: TpgnFormatOptions) of object;

  { A connection the compare can run on. }
  TpgnCompareTarget = record
    Caption: string;
    Env: TpgnEnvironment;
    Adapter: TpgnAdapter;
    IsBusy: TpgnBusyFunc;   // its tab is running a query (nil: never)
  end;
  TpgnCompareTargets = array of TpgnCompareTarget;

  { Connect... in a connection drop-down: the user picks a saved Oracle
    (AOracle) or PostgreSQL connection and it's opened, to stay open after
    the window closes. False when nothing was connected. }
  TpgnConnectFunc = function(AOracle: Boolean; out ATarget: TpgnCompareTarget): Boolean of object;

  TpgnReviewSetup = record
    Before: string;
    Source: string;              // 'the selection' / 'the editor', for the report
    OrigFile: string;            // the file the tab has open ('' = none): never saved over
    Convert: TpgnConvertFunc;
    FromTargets: TpgnCompareTargets;   // Oracle sessions (the original runs there)
    ToTargets: TpgnCompareTargets;     // PostgreSQL sessions (the converted SQL runs there)
    DefaultFrom, DefaultTo: Integer;
    LookupFrom: string;          // where functions are looked up ('' = nowhere)
    RowLimit, FontSize: Integer;
    Theme: string;
    Profiles: TpgnFormatProfiles;   // the format profiles, as in the Format window
    ProfileIndex: Integer;          // the one used last (the window starts on it)
    SetFormat: TpgnSetFormatProc;   // nil: no Format drop-down
    SetSource: TpgnSetSourceProc;   // the Original SQL as edited in the window (nil: read-only)
    Keymap: string;                 // the keymap in use, for the comment keys
    Connect: TpgnConnectFunc;       // nil: no Connect... in the drop-downs
  end;

{ Shows the window. ASaved: the file the converted SQL was saved to ('' if
  it wasn't). }
procedure ReviewConversion(AOwner: TComponent; const ASetup: TpgnReviewSetup; out ASaved, ASummary: string);

implementation

const
  ShownRows = 100;
  RemoveName = 'Remove the name';
  ConnectLine = 'Connect...';
  SchemaWhy = 'Without its schema name PostgreSQL finds a table or function through search_path, so it ' +
    'could read a different one. Tick to remove the name, or pick or type a PostgreSQL schema to put in its ' +
    'place. Packages and PL/SQL blocks are left alone.';

type
  TConvertWindow = class(TForm)
  private
    FSetup: TpgnReviewSetup;
    FJob: TpgnConvJob;
    FBeforeText, FAfterText, FSummaryText, FSaved: string;
    FChecks: array[TpgnConvRule] of TCheckBox;
    FSchemaChecks: array of TCheckBox;
    FSchemaNames: TStringList;
    // schema names to remove or rename: a box and a drop-down per schema
    FNameChecks: array of TCheckBox;
    FNameCombos: array of TComboBox;
    FNameList: TStringList;
    FFormatCombo: TComboBox;
    // the PostgreSQL (to) connection's schemas and search_path, read once per connection
    FToInfoFor: Integer;
    FToSchemas, FToPath: TpgnStringArray;
    FToWhyNot: string;
    FFillingNames: Boolean;   // the drop-downs are being refilled: not a pick
    FRulesP: TPanel;          // the rules found, filled after the first conversion
    FBusy: Boolean;           // converting (lookups on the database may take a while)
    FStarted: Boolean;        // the first conversion has been asked for
    // the ticks, kept through edits of the Original SQL (the boxes are
    // rebuilt when what's found changes)
    FTickKnown, FTickOn: array[TpgnConvRule] of Boolean;
    FFuncOff: TStringList;    // schemas whose functions aren't marked
    FNameOn: TStringList;     // schema names ticked to remove or rename
    FNameText: TStringList;   // schema=what its drop-down says
    FRulesBox: TScrollBox;
    FEditTimer: TTimer;       // converts a moment after typing stops
    FCopyOrigBtn: TButton;
    FImportBtn: TButton;
    FImportedFile: string;    // the file the Original SQL was imported from ('' = none)
    FBaseText: string;        // the Original SQL as it came (from the editor, or the file)
    FFindText: string;
    FChordK: Boolean;         // Seattle: Ctrl+K was pressed, the second key comes
    FFromNone, FToNone: string;   // what a drop-down says with no connection open
    FLastFrom, FLastTo: Integer;  // the drop-downs' picks, to go back to when Connect... is canceled
    FSummary: TLabel;
    FFromCombo, FToCombo: TComboBox;
    FFromBadge, FToBadge: TLabel;
    FBefore, FAfter: TSynEdit;
    FHlBefore, FHlAfter: TSynSQLSyn;
    FNotes: TMemo;
    FCompare, FCompareAll, FStop: TButton;
    FResult: TLabel;
    FGridA, FGridB: TpgnResultGrid;
    FGridALabel, FGridBLabel: TLabel;
    FGridsP, FGridAP: TPanel;
    FGridShare: Double;   // the Oracle grid's share of the width
    FCopyBtn, FSaveBtn, FCloseBtn: TButton;
    FRowLimit: Integer;
    FRunBefore, FRunAfter: string;   // the two statements compared (no ; or /)
    FLimitUsed: Integer;
    FRunning: Boolean;
    FPhase: Integer;
    FFromAdapter, FToAdapter: TpgnAdapter;
    FResA, FResB: TpgnResultSet;
    FErr: string;
    procedure GridsResize(Sender: TObject);
    procedure GridSplitMoved(Sender: TObject);
    procedure CompareClick(Sender: TObject);
    procedure CompareAllClick(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure StartRun(ALimit: Integer);
    procedure RunDone(Sender: TObject);
    procedure ShowComparison;
    procedure SetRunning(AValue: Boolean);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure Recompute;
    procedure RuleClick(Sender: TObject);
    procedure ConnChange(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure SaveAsClick(Sender: TObject);
    procedure ExportHtmlClick(Sender: TObject);
    procedure ExportCsvClick(Sender: TObject);
    procedure SaveReport(const AText, AExt, AFilter: string);
    procedure ShowBadges;
    procedure CompareState;
    function FromTarget: Integer;
    function ToTarget: Integer;
    procedure BuildRules(AParent: TWinControl; AFound: TpgnConvJob);
    function MakeEditor(AParent: TWinControl; const ACaption: string; out AHl: TSynSQLSyn;
      AFontSize: Integer; const ATheme: string; out AHead: TPanel): TSynEdit;
    procedure FormatChange(Sender: TObject);
    procedure NameSelected(Sender: TObject);
    procedure NameEdited(Sender: TObject);
    procedure NameChanged(Sender: TObject);
    procedure ReadToInfo;
    procedure FillNameCombos;
    function NameTarget(AIndex: Integer): string;
    procedure AddSchemaChecks(ALines: TStrings);
    procedure WindowShow(Sender: TObject);
    procedure SaveTicks;
    procedure TicksToJob;
    procedure ConvertSource(AData: PtrInt);
    procedure OriginalChange(Sender: TObject);
    procedure EditTimerTick(Sender: TObject);
    procedure OriginalKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ConvertedKeyPress(Sender: TObject; var Key: Char);
    procedure CopyOriginalClick(Sender: TObject);
    procedure ImportClick(Sender: TObject);
    procedure FillConnCombo(ACombo: TComboBox; const ATargets: TpgnCompareTargets; const ANone: string;
      ASelect: Integer);
    function ConnectFrom(ACombo: TComboBox): Boolean;
    procedure FindInOriginal(AAsk: Boolean);
    procedure FirstConvert(AData: PtrInt);
    procedure JobProgress(const AText: string);
    procedure ShowConverted;
    procedure StartThread(AAdapter: TpgnAdapter; const AStatement: string);
    function AskOnTop(const ATitle, AText, AYes, ANo: string): Boolean;
    procedure TellOnTop(const ATitle, AText: string);
  public
    destructor Destroy; override;
  end;

destructor TConvertWindow.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  FResA.Free;
  FResB.Free;
  FJob.Free;
  FSchemaNames.Free;
  FNameList.Free;
  FFuncOff.Free;
  FNameOn.Free;
  FNameText.Free;
  inherited Destroy;
end;

function TConvertWindow.MakeEditor(AParent: TWinControl; const ACaption: string; out AHl: TSynSQLSyn;
  AFontSize: Integer; const ATheme: string; out AHead: TPanel): TSynEdit;
var
  L: TLabel;
begin
  // the caption, on a strip that can take more (the Format drop-down)
  AHead := TPanel.Create(Self);
  AHead.Parent := AParent;
  AHead.Align := alTop;
  AHead.BevelOuter := bvNone;
  AHead.Caption := '';
  AHead.Height := Scale96ToScreen(30);
  L := TLabel.Create(Self);
  L.Parent := AHead;
  L.Align := alLeft;
  L.Layout := tlCenter;
  L.Caption := ACaption;
  L.Font.Style := [fsBold];
  L.BorderSpacing.Left := Scale96ToScreen(4);
  L.BorderSpacing.Right := Scale96ToScreen(8);
  AHl := TSynSQLSyn.Create(Self);
  AHl.SQLDialect := sqlOracle;
  ApplyEditorTheme(AHl, ATheme);
  Result := TSynEdit.Create(Self);
  Result.Parent := AParent;
  Result.Align := alClient;
  Result.Highlighter := AHl;
  Result.ReadOnly := True;
  Result.RightEdge := -1;
  // the caret stays in the text: a click right of a line goes to its end
  Result.Options := Result.Options - [eoScrollPastEol];
  {$IFDEF WINDOWS}
  Result.Font.Name := 'Consolas';
  {$ELSE}
  Result.Font.Name := 'Monospace';
  {$ENDIF}
  Result.Font.Size := AFontSize;
  SmoothFont(Result.Font);
  Result.Color := clPgnWork;
  Result.Gutter.Color := TColor($00FAF8F7);
end;

function TConvertWindow.FromTarget: Integer;
begin
  Result := -1;
  if (FFromCombo <> nil) and (FFromCombo.ItemIndex >= 0) and (FFromCombo.ItemIndex <= High(FSetup.FromTargets)) then
  begin
    Result := FFromCombo.ItemIndex;
  end;
end;

function TConvertWindow.ToTarget: Integer;
begin
  Result := -1;
  if (FToCombo <> nil) and (FToCombo.ItemIndex >= 0) and (FToCombo.ItemIndex <= High(FSetup.ToTargets)) then
  begin
    Result := FToCombo.ItemIndex;
  end;
end;

procedure TConvertWindow.SetRunning(AValue: Boolean);
begin
  FRunning := AValue;
  FCompare.Enabled := not AValue;
  FCompareAll.Enabled := not AValue;
  FStop.Visible := AValue;
  FCloseBtn.Enabled := not AValue;
  FFromCombo.Enabled := not AValue and ((Length(FSetup.FromTargets) > 0) or Assigned(FSetup.Connect));
  FToCombo.Enabled := not AValue and ((Length(FSetup.ToTargets) > 0) or Assigned(FSetup.Connect));
  if AValue then
  begin
    Screen.Cursor := crHourGlass;
  end
  else
  begin
    Screen.Cursor := crDefault;
    CompareState;
  end;
end;

procedure TConvertWindow.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  // the queries report back to this window: it stays until they're done
  CanClose := not FRunning and not FBusy;
end;

procedure TConvertWindow.CompareClick(Sender: TObject);
begin
  if not FBusy then
  begin
    StartRun(FRowLimit);
  end;
end;

procedure TConvertWindow.CompareAllClick(Sender: TObject);
begin
  if not FBusy then
  begin
    StartRun(0);
  end;
end;

procedure TConvertWindow.StopClick(Sender: TObject);
begin
  try
    if FPhase = 1 then
    begin
      FFromAdapter.CancelCurrent;
    end
    else
    begin
      FToAdapter.CancelCurrent;
    end;
  except
    on E: Exception do
    begin
      // it stops when it stops
    end;
  end;
end;

{ A question over this window (never behind it): True for AYes. ANo is the
  default (Enter, Esc). }
function TConvertWindow.AskOnTop(const ATitle, AText, AYes, ANo: string): Boolean;
var
  D: TForm;
  L: TLabel;
  BYes, BNo: TButton;
  M, W, K, Lines: Integer;
  Paras: TStringList;
begin
  D := TForm.CreateNew(nil);
  try
    D.Caption := ATitle;
    D.BorderStyle := bsDialog;
    D.PopupMode := pmExplicit;
    D.PopupParent := Self;
    D.Position := poOwnerFormCenter;
    SmoothFont(D.Font);
    M := Scale96ToScreen(12);
    W := Scale96ToScreen(440);
    L := TLabel.Create(D);
    L.Parent := D;
    L.WordWrap := True;
    L.AutoSize := False;
    L.Caption := AText;
    // measured here: a wrapped label doesn't know its height until shown
    D.HandleNeeded;
    D.Canvas.Font.Assign(L.Font);
    Paras := TStringList.Create;
    try
      Paras.Text := AText;
      Lines := 0;
      for K := 0 to Paras.Count - 1 do
      begin
        Inc(Lines, Max(1, Ceil(D.Canvas.TextWidth(Paras[K]) / Max(1, W - Scale96ToScreen(16)))));
      end;
    finally
      Paras.Free;
    end;
    L.SetBounds(M, M, W, Lines * D.Canvas.TextHeight('Ag') + Scale96ToScreen(6));
    BNo := TButton.Create(D);
    BNo.Parent := D;
    BNo.Caption := ANo;
    BNo.ModalResult := mrNo;
    BNo.Default := True;
    BNo.Cancel := True;
    BYes := TButton.Create(D);
    BYes.Parent := D;
    BYes.Caption := AYes;
    BYes.ModalResult := mrYes;
    D.ClientWidth := W + 2 * M;
    D.ClientHeight := L.Top + L.Height + M + Scale96ToScreen(30) + M;
    BNo.SetBounds(D.ClientWidth - M - Scale96ToScreen(130), D.ClientHeight - M - Scale96ToScreen(30),
      Scale96ToScreen(130), Scale96ToScreen(30));
    BYes.SetBounds(BNo.Left - Scale96ToScreen(8) - Scale96ToScreen(150), BNo.Top, Scale96ToScreen(150),
      Scale96ToScreen(30));
    D.ActiveControl := BNo;
    Result := D.ShowModal = mrYes;
  finally
    D.Free;
  end;
end;

{ A note over this window (never behind it). }
procedure TConvertWindow.TellOnTop(const ATitle, AText: string);
var
  D: TForm;
begin
  D := CreateMessageDialog(AText, mtInformation, [mbOK]);
  try
    D.Caption := ATitle;
    D.PopupMode := pmExplicit;
    D.PopupParent := Self;
    D.Position := poOwnerFormCenter;
    D.ShowModal;
  finally
    D.Free;
  end;
end;

{ Asks before a run on a production connection; False (and AWhy, for the
  line under the button) when it isn't to run. }
function ConfirmTarget(AWin: TConvertWindow; const T: TpgnCompareTarget; out AWhy: string): Boolean;
begin
  AWhy := '';
  // a tab's session can't take a second query while its own runs
  if Assigned(T.IsBusy) and T.IsBusy() then
  begin
    AWhy := T.Caption + ' is running a query. Wait for it to finish (or stop it), then run again.';
    AWin.TellOnTop('Run Both and Compare', AWhy);
    Result := False;
    Exit;
  end;
  Result := True;
  if T.Env = enProduction then
  begin
    Result := AWin.AskOnTop('Run on production', 'Run on ' + T.Caption + '?' + LineEnding + LineEnding +
      'It''s a production connection. The query only reads (SELECT), but it does run there.',
      'Run on Production', 'Don''t Run');
    if not Result then
    begin
      AWhy := 'Don''t Run was chosen for the production connection ' + T.Caption + '.';
    end;
  end;
end;

procedure TConvertWindow.StartRun(ALimit: Integer);
var
  Why: string;
begin
  FResult.Hint := '';
  if ToTarget < 0 then
  begin
    FResult.Caption := 'Not run: choose a PostgreSQL connection to test on.';
    Exit;
  end;
  if (FRunBefore = '') or (FRunAfter = '') then
  begin
    FResult.Caption := 'Not run: it compares one SELECT at a time.';
    Exit;
  end;
  FFromAdapter := nil;
  if FromTarget >= 0 then
  begin
    if not ConfirmTarget(Self, FSetup.FromTargets[FromTarget], Why) then
    begin
      FResult.Caption := 'Not run: ' + Why;
      Exit;
    end;
    FFromAdapter := FSetup.FromTargets[FromTarget].Adapter;
  end;
  if not ConfirmTarget(Self, FSetup.ToTargets[ToTarget], Why) then
  begin
    FResult.Caption := 'Not run: ' + Why;
    Exit;
  end;
  FToAdapter := FSetup.ToTargets[ToTarget].Adapter;
  FreeAndNil(FResA);
  FreeAndNil(FResB);
  FGridA.ShowData(nil);
  FGridB.ShowData(nil);
  FErr := '';
  FLimitUsed := ALimit;
  SetRunning(True);
  if FFromAdapter <> nil then
  begin
    FPhase := 1;
    FResult.Caption := 'Running the original on Oracle...';
    StartThread(FFromAdapter, FRunBefore);
  end
  else
  begin
    FPhase := 2;
    FResult.Caption := 'Running the converted SQL on PostgreSQL...';
    StartThread(FToAdapter, FRunAfter);
  end;
end;

{ Runs one statement off the window's thread. On PostgreSQL with
  auto-commit off it runs inside a savepoint, so a failure undoes only
  itself: the tab's transaction (and its pending work) is left usable. }
procedure TConvertWindow.StartThread(AAdapter: TpgnAdapter; const AStatement: string);
var
  Stmts: TpgnStringArray;
  T: TpgnQueryThread;
begin
  SetLength(Stmts, 1);
  Stmts[0] := AStatement;
  T := TpgnQueryThread.Create(AAdapter, Stmts, FLimitUsed, @RunDone);
  if (AAdapter.Dialect = sdPostgreSQL) and not AAdapter.AutoCommit then
  begin
    T.SavepointBase := 'pgn_compare_';
    T.SavepointStart := 1;
    T.SavepointAll := True;
  end;
  T.Start;
end;

procedure TConvertWindow.RunDone(Sender: TObject);
var
  T: TpgnQueryThread;
  L: TFPList;
  I: Integer;
  R: TpgnResultSet;
begin
  T := Sender as TpgnQueryThread;
  R := nil;
  L := T.TakeResults;
  try
    for I := 0 to L.Count - 1 do
    begin
      if (R = nil) and TpgnResultSet(L[I]).ReturnsRows then
      begin
        R := TpgnResultSet(L[I]);
      end
      else
      begin
        TpgnResultSet(L[I]).Free;
      end;
    end;
  finally
    L.Free;
  end;
  if T.ErrorText <> '' then
  begin
    R.Free;
    if FPhase = 1 then
    begin
      FErr := 'The original failed on Oracle: ' + T.ErrorText;
    end
    else
    begin
      FErr := 'The converted SQL failed on PostgreSQL: ' + T.ErrorText;
    end;
    SetRunning(False);
    ShowComparison;
    Exit;
  end;
  if T.Stopped then
  begin
    R.Free;
    FErr := 'Stopped.';
    SetRunning(False);
    ShowComparison;
    Exit;
  end;
  if FPhase = 1 then
  begin
    FResA := R;
    FPhase := 2;
    FResult.Caption := 'Running the converted SQL on PostgreSQL...';
    StartThread(FToAdapter, FRunAfter);
    Exit;
  end;
  FResB := R;
  SetRunning(False);
  ShowComparison;
end;

var
  DotFormat: TFormatSettings;

{ A value as the comparison sees it: what the two engines show differently
  made the same. NULL and empty text are one (Oracle can't store ''). }
function Level(const V: string; AIsNull: Boolean): string;
var
  X: Double;
  S, D, T: string;
  K: Integer;
begin
  S := TrimRight(V);
  if AIsNull or (S = '') then
  begin
    Result := #0'NULL';
    Exit;
  end;
  // numbers by value: 1.5 = 1.50, -0 = 0
  if TryStrToFloat(Trim(S), X, DotFormat) and (Pos(' ', Trim(S)) = 0) then
  begin
    if X = 0 then
    begin
      X := 0;
    end;
    Result := FloatToStrF(X, ffGeneral, 15, 0, DotFormat);
    Exit;
  end;
  // dates and times: YYYY-MM-DD[ HH:MM:SS[.fff]] with midnight and zero fractions dropped
  if (Length(S) >= 10) and (S[5] = '-') and (S[8] = '-') then
  begin
    D := Copy(S, 1, 10);
    T := '';
    if (Length(S) > 11) and (S[11] in [' ', 'T']) then
    begin
      T := Copy(S, 12, MaxInt);
      // a time zone or fraction: keep digits, drop trailing zeros of the fraction
      K := Pos('.', T);
      if K > 0 then
      begin
        while (Length(T) > K) and (T[Length(T)] = '0') do
        begin
          Delete(T, Length(T), 1);
        end;
        if T[Length(T)] = '.' then
        begin
          Delete(T, Length(T), 1);
        end;
      end;
      if T = '00:00:00' then
      begin
        T := '';
      end;
    end;
    if T <> '' then
    begin
      Result := D + ' ' + T;
    end
    else
    begin
      Result := D;
    end;
    Exit;
  end;
  Result := S;
end;

function RowKey(R: TpgnResultSet; ARow: Integer): string;
var
  C: Integer;
begin
  Result := '';
  for C := 0 to High(R.Rows[ARow].Values) do
  begin
    if C > 0 then
    begin
      Result := Result + #9;
    end;
    Result := Result + Level(R.Rows[ARow].Values[C], (C <= High(R.Rows[ARow].Nulls)) and R.Rows[ARow].Nulls[C]);
  end;
end;

{ Which of A's rows have no match in B (each B row matches once). }
function Unmatched(A, B: TpgnResultSet): TpgnBoolArray;
var
  Counts: TStringList;
  I, K: Integer;
  Key: string;
begin
  Result := nil;
  SetLength(Result, A.RowCount);
  Counts := TStringList.Create;
  try
    Counts.Sorted := True;
    Counts.CaseSensitive := True;
    Counts.Duplicates := dupIgnore;
    if B <> nil then
    begin
      for I := 0 to B.RowCount - 1 do
      begin
        Key := RowKey(B, I);
        K := Counts.IndexOf(Key);
        if K < 0 then
        begin
          K := Counts.AddObject(Key, TObject(PtrInt(0)));
        end;
        Counts.Objects[K] := TObject(PtrInt(Counts.Objects[K]) + 1);
      end;
    end;
    for I := 0 to A.RowCount - 1 do
    begin
      K := Counts.IndexOf(RowKey(A, I));
      if (K >= 0) and (PtrInt(Counts.Objects[K]) > 0) then
      begin
        Counts.Objects[K] := TObject(PtrInt(Counts.Objects[K]) - 1);
        Result[I] := False;
      end
      else
      begin
        Result[I] := True;
      end;
    end;
  finally
    Counts.Free;
  end;
end;

{ The first rows of R, with a ≠ column in front for rows without a match. }
function ShownSet(R: TpgnResultSet; const AMarks: TpgnBoolArray): TpgnResultSet;
var
  I, C, N: Integer;
begin
  Result := TpgnResultSet.Create;
  Result.ReturnsRows := True;
  SetLength(Result.Columns, R.ColumnCount + 1);
  Result.Columns[0] := #$E2#$89#$A0;   // ≠
  for C := 0 to R.ColumnCount - 1 do
  begin
    Result.Columns[C + 1] := R.Columns[C];
  end;
  N := Min(R.RowCount, ShownRows);
  SetLength(Result.Rows, N);
  for I := 0 to N - 1 do
  begin
    SetLength(Result.Rows[I].Values, R.ColumnCount + 1);
    SetLength(Result.Rows[I].Nulls, R.ColumnCount + 1);
    if (I <= High(AMarks)) and AMarks[I] then
    begin
      Result.Rows[I].Values[0] := #$E2#$89#$A0;
    end
    else
    begin
      Result.Rows[I].Values[0] := '';
    end;
    Result.Rows[I].Nulls[0] := False;
    for C := 0 to R.ColumnCount - 1 do
    begin
      Result.Rows[I].Values[C + 1] := R.Rows[I].Values[C];
      Result.Rows[I].Nulls[C + 1] := (C <= High(R.Rows[I].Nulls)) and R.Rows[I].Nulls[C];
    end;
  end;
end;

{ A message as a one-column result, a row per line. }
function MessageSet(const AText: string): TpgnResultSet;
var
  L: TStringList;
  I: Integer;
begin
  Result := TpgnResultSet.Create;
  Result.ReturnsRows := True;
  SetLength(Result.Columns, 1);
  Result.Columns[0] := 'Message';
  L := TStringList.Create;
  try
    L.Text := AText;
    SetLength(Result.Rows, L.Count);
    for I := 0 to L.Count - 1 do
    begin
      SetLength(Result.Rows[I].Values, 1);
      SetLength(Result.Rows[I].Nulls, 1);
      Result.Rows[I].Values[0] := L[I];
      Result.Rows[I].Nulls[0] := False;
    end;
  finally
    L.Free;
  end;
end;

procedure TConvertWindow.ShowComparison;
var
  MA, MB: TpgnBoolArray;
  OnlyA, OnlyB, I: Integer;
  Msg, Limited, Of100: string;
  Partial: Boolean;
begin
  FCompareAll.Visible := False;
  if FResA <> nil then
  begin
    MB := Unmatched(FResB, FResA);
  end;
  if FResB <> nil then
  begin
    if FResA <> nil then
    begin
      MA := Unmatched(FResA, FResB);
    end;
  end;
  if FResA <> nil then
  begin
    FGridA.ShowData(ShownSet(FResA, MA));
  end;
  if FResB <> nil then
  begin
    FGridB.ShowData(ShownSet(FResB, MB));
  end;
  FResult.Hint := '';
  if FErr <> '' then
  begin
    // the whole message where it's easy to read: in the grid of the side that failed
    if FPhase = 1 then
    begin
      FGridA.ShowData(MessageSet(FErr));
    end
    else
    begin
      FGridB.ShowData(MessageSet(FErr));
    end;
    // the first line; the whole message (PostgreSQL's LINE and ^) on hover
    FResult.Caption := Trim(Copy(FErr + LineEnding, 1, Pos(#10, FErr + #10) - 1));
    FResult.Hint := FErr;
    FResult.ShowHint := True;
    Exit;
  end;
  if FResB = nil then
  begin
    FResult.Caption := 'The converted SQL returned no rows to show.';
    Exit;
  end;
  Of100 := '';
  if (FResB.RowCount > ShownRows) or ((FResA <> nil) and (FResA.RowCount > ShownRows)) then
  begin
    Of100 := ' The grids show the first ' + IntToStr(ShownRows) + ' rows of each.';
  end;
  if FResA = nil then
  begin
    FResult.Caption := 'PostgreSQL: ' + FormatFloat('#,##0', FResB.RowCount) + ' rows. No Oracle connection, so ' +
      'there''s nothing to compare with.' + Of100;
    Exit;
  end;
  OnlyA := 0;
  OnlyB := 0;
  for I := 0 to High(MA) do
  begin
    if MA[I] then
    begin
      Inc(OnlyA);
    end;
  end;
  for I := 0 to High(MB) do
  begin
    if MB[I] then
    begin
      Inc(OnlyB);
    end;
  end;
  Partial := (FLimitUsed > 0) and (FResA.HasMoreRows or FResB.HasMoreRows or
    (FResA.RowCount >= FLimitUsed) or (FResB.RowCount >= FLimitUsed));
  Limited := '';
  if Partial then
  begin
    Limited := ' (the first ' + FormatFloat('#,##0', FLimitUsed) + ' rows of each: the row limit)';
    FCompareAll.Visible := True;
  end;
  if FResA.ColumnCount <> FResB.ColumnCount then
  begin
    Msg := 'Different: Oracle returns ' + IntToStr(FResA.ColumnCount) + ' columns, PostgreSQL ' +
      IntToStr(FResB.ColumnCount) + '.';
  end
  else if (OnlyA = 0) and (OnlyB = 0) then
  begin
    Msg := 'Same rows: ' + FormatFloat('#,##0', FResA.RowCount) + ' from each' + Limited + '.';
  end
  else
  begin
    Msg := 'Different: ' + FormatFloat('#,##0', OnlyA) + ' row(s) only in Oracle, ' + FormatFloat('#,##0', OnlyB) +
      ' only in PostgreSQL, marked ' + #$E2#$89#$A0 + ' (Oracle ' + FormatFloat('#,##0', FResA.RowCount) +
      ' rows, PostgreSQL ' + FormatFloat('#,##0', FResB.RowCount) + ')' + Limited + '.';
    if Partial then
    begin
      Msg := Msg + ' With a row limit the first rows can simply be different ones: Compare All Rows.';
    end;
  end;
  FResult.Caption := Msg + Of100 + ' Order is ignored; numbers, dates and empty text are compared by meaning.';
end;

procedure TConvertWindow.BuildRules(AParent: TWinControl; AFound: TpgnConvJob);
var
  Box: TScrollBox;
  G: TpgnConvGroup;
  R: TpgnConvRule;
  Y, M, K, N: Integer;
  L: TLabel;
  Any: Boolean;
  Info: TpgnRuleInfo;
  Defaults: TpgnConvRules;
  Sch: TStringList;
  C: TCheckBox;
  Cb: TComboBox;
  Cap: string;
const
  Heads: array[TpgnConvGroup] of string = ('Same meaning, runs on both', 'Could change what a query returns',
    'PostgreSQL only (won''t run on Oracle 19c)', 'Notes only: TODO PG comments');

  procedure Head(const ACaption: string);
  begin
    L := TLabel.Create(Self);
    L.Parent := Box;
    L.Caption := ACaption;
    L.Font.Style := [fsBold];
    L.SetBounds(M, Y, Scale96ToScreen(330), L.Height);
    Inc(Y, Scale96ToScreen(22));
  end;

  function Check(const ACaption, AHint: string; AChecked: Boolean): TCheckBox;
  begin
    Result := TCheckBox.Create(Self);
    Result.Parent := Box;
    Result.Caption := ACaption;
    Result.Hint := AHint;
    Result.ShowHint := AHint <> '';
    Result.Checked := AChecked;
    Result.SetBounds(M, Y, Scale96ToScreen(340), Result.Height);
    Result.OnClick := @RuleClick;
    Inc(Y, Scale96ToScreen(26));
  end;

begin
  Defaults := DefaultConvRules;
  Box := TScrollBox.Create(Self);
  FRulesBox := Box;
  Box.Parent := AParent;
  Box.Align := alClient;
  Box.BorderStyle := bsNone;
  Box.HorzScrollBar.Visible := False;
  M := Scale96ToScreen(8);
  Y := M;
  FSchemaNames := TStringList.Create;
  FNameList := TStringList.Create;
  for G := Low(TpgnConvGroup) to High(TpgnConvGroup) do
  begin
    Any := False;
    for R := Low(TpgnConvRule) to High(TpgnConvRule) do
    begin
      Info := RuleInfo(R);
      if (Info.Group <> G) or (AFound.Counts[R] = 0) or (R = cfFunctions) then
      begin
        Continue;
      end;
      if not Any then
      begin
        Head(Heads[G]);
        Any := True;
      end;
      FChecks[R] := Check(Info.Caption + '  (' + IntToStr(AFound.Counts[R]) + ')', Info.Why,
        (FTickKnown[R] and FTickOn[R]) or (not FTickKnown[R] and (R in Defaults)));
    end;
    // stored functions: one box per schema, with the notes
    if (G = cgFlag) and (Length(AFound.Funcs) > 0) then
    begin
      if not Any then
      begin
        Head(Heads[G]);
        Any := True;
      end;
      Sch := AFound.SchemaCalls;
      try
        for K := 0 to Sch.Count - 1 do
        begin
          if Sch[K] = '' then
          begin
            Cap := 'Mark functions, schema unknown';
          end
          else
          begin
            Cap := 'Mark ' + Sch[K] + ' functions';
          end;
          N := PtrInt(Sch.Objects[K]);
          C := Check(Cap + '  (' + IntToStr(N) + ' call(s))', RuleInfo(cfFunctions).Why,
            FFuncOff.IndexOf(Sch[K]) < 0);
          SetLength(FSchemaChecks, Length(FSchemaChecks) + 1);
          FSchemaChecks[High(FSchemaChecks)] := C;
          FSchemaNames.Add(Sch[K]);
        end;
      finally
        Sch.Free;
      end;
    end;
    if Any then
    begin
      Inc(Y, Scale96ToScreen(8));
    end;
    // schema names: after the other rules that could change what a query returns
    if (G = cgChanges) and (Length(AFound.Schemas) > 0) then
    begin
      Head('Schema names (could change what a query returns)');
      for K := 0 to High(AFound.Schemas) do
      begin
        C := Check(AFound.Schemas[K].Name + '.  (' + SchemaCountText(AFound.Schemas[K]) + ')', SchemaWhy,
          FNameOn.IndexOfName(AFound.Schemas[K].Name) >= 0);
        Cb := TComboBox.Create(Self);
        Cb.Parent := Box;
        Cb.Style := csDropDown;
        Cb.Items.Add(RemoveName);
        Cb.ItemIndex := 0;
        if FNameText.IndexOfName(AFound.Schemas[K].Name) >= 0 then
        begin
          Cb.Text := FNameText.Values[AFound.Schemas[K].Name];   // what it said before the edit
        end;
        Cb.Hint := 'Remove the name, or pick or type the PostgreSQL schema to use instead';
        Cb.ShowHint := True;
        Cb.SetBounds(M + Scale96ToScreen(22), Y - Scale96ToScreen(2), Scale96ToScreen(250), Cb.Height);
        Cb.OnSelect := @NameSelected;
        Cb.OnChange := @NameChanged;
        Cb.OnEditingDone := @NameEdited;
        Inc(Y, Cb.Height + Scale96ToScreen(6));
        SetLength(FNameChecks, Length(FNameChecks) + 1);
        FNameChecks[High(FNameChecks)] := C;
        SetLength(FNameCombos, Length(FNameCombos) + 1);
        FNameCombos[High(FNameCombos)] := Cb;
        FNameList.Add(AFound.Schemas[K].Name);
      end;
      Inc(Y, Scale96ToScreen(8));
    end;
  end;
  if Y = M then
  begin
    L := TLabel.Create(Self);
    L.Parent := Box;
    L.Caption := 'Nothing Oracle-only found.';
    L.SetBounds(M, Y, Scale96ToScreen(300), L.Height);
  end;
end;

{ The window shows first; the first conversion (with its lookups on the
  database) runs right after, saying what it's doing on the top line. }
procedure TConvertWindow.WindowShow(Sender: TObject);
begin
  if not FStarted then
  begin
    FStarted := True;
    Application.QueueAsyncCall(@FirstConvert, 0);
  end;
end;

procedure TConvertWindow.FirstConvert(AData: PtrInt);
begin
  ConvertSource(0);
end;

{ Converts the Original SQL as it stands and builds the boxes again from
  what's found in it: on opening, and a moment after an edit. What each
  rule finds is counted whether or not it's on, so one conversion fills
  both the boxes and the Converted SQL. Ticks are kept: a rule that goes
  and comes back has its last setting. }
procedure TConvertWindow.ConvertSource(AData: PtrInt);
var
  R: TpgnConvRule;
begin
  if FBusy or FRunning then
  begin
    FEditTimer.Enabled := True;   // again in a moment
    Exit;
  end;
  FBusy := True;
  Screen.Cursor := crHourGlass;
  try
    SaveTicks;
    FBeforeText := FBefore.Text;
    if Assigned(FSetup.SetSource) then
    begin
      FSetup.SetSource(FBeforeText);
    end;
    TicksToJob;
    FJob.OnProgress := @JobProgress;
    JobProgress('Converting...');
    FAfterText := FSetup.Convert(FJob);
    JobProgress('Showing the result...');
    // the boxes again, for what this SQL holds
    FreeAndNil(FRulesBox);
    for R := Low(TpgnConvRule) to High(TpgnConvRule) do
    begin
      FChecks[R] := nil;
    end;
    FSchemaChecks := nil;
    FNameChecks := nil;
    FNameCombos := nil;
    FreeAndNil(FSchemaNames);
    FreeAndNil(FNameList);
    BuildRules(FRulesP, FJob);
    FillNameCombos;
  finally
    Screen.Cursor := crDefault;
    FBusy := False;
  end;
  ShowConverted;
end;

{ Typing in the Original SQL: the conversion follows a moment after it stops. }
procedure TConvertWindow.OriginalChange(Sender: TObject);
begin
  if not FStarted then
  begin
    Exit;
  end;
  FEditTimer.Enabled := False;
  FEditTimer.Enabled := True;
end;

procedure TConvertWindow.EditTimerTick(Sender: TObject);
begin
  FEditTimer.Enabled := False;
  if FBefore.Text <> FBeforeText then
  begin
    ConvertSource(0);
  end;
end;

{ The editor's own keys in the Original SQL: comment and uncomment as the
  keymap has them, Find and Find Next. }
procedure TConvertWindow.OriginalKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  // Seattle: Ctrl+K, then Ctrl+C comments and Ctrl+U uncomments
  if FChordK then
  begin
    if Key in [VK_CONTROL, VK_SHIFT, VK_MENU] then
    begin
      Exit;
    end;
    FChordK := False;
    if (Key = VK_C) and (ssCtrl in Shift) then
    begin
      CommentEditorLines(FBefore, cmComment);
    end
    else if (Key = VK_U) and (ssCtrl in Shift) then
    begin
      CommentEditorLines(FBefore, cmUncomment);
    end;
    Key := 0;
    Exit;
  end;
  if SameText(FSetup.Keymap, KeymapSeattle) and (Key = VK_K) and (Shift = [ssCtrl]) then
  begin
    FChordK := True;
    Key := 0;
  end
  else if (Key = VK_OEM_2) and (Shift = [ssCtrl]) then
  begin
    CommentEditorLines(FBefore, cmToggle);
    Key := 0;
  end
  else if SameText(FSetup.Keymap, KeymapAmphibian) and (Key = VK_B) and (Shift = [ssCtrl]) then
  begin
    CommentEditorLines(FBefore, cmComment);
    Key := 0;
  end
  else if SameText(FSetup.Keymap, KeymapAmphibian) and (Key = VK_B) and (Shift = [ssCtrl, ssShift]) then
  begin
    CommentEditorLines(FBefore, cmUncomment);
    Key := 0;
  end
  else if (Key = VK_O) and (Shift = [ssCtrl]) then
  begin
    ImportClick(nil);
    Key := 0;
  end
  else if (Key = VK_F) and (Shift = [ssCtrl]) then
  begin
    FindInOriginal(True);
    Key := 0;
  end
  else if (Key = VK_F3) and (Shift = []) then
  begin
    FindInOriginal(FFindText = '');
    Key := 0;
  end;
end;

{ Find in the Original SQL, from the caret on, around the end once. }
procedure TConvertWindow.FindInOriginal(AAsk: Boolean);
var
  S: string;
begin
  if AAsk then
  begin
    S := FFindText;
    if FBefore.SelAvail and (Pos(#10, FBefore.SelText) = 0) then
    begin
      S := FBefore.SelText;
    end;
    if not InputQuery('Find', 'Find in the Original SQL:', S) or (S = '') then
    begin
      Exit;
    end;
    FFindText := S;
  end;
  if FBefore.SearchReplace(FFindText, '', []) = 0 then
  begin
    // not from here on: once more from the top
    if FBefore.SearchReplace(FFindText, '', [ssoEntireScope]) = 0 then
    begin
      FSummary.Caption := '"' + FFindText + '" isn''t in the Original SQL.';
    end;
  end;
end;

{ The Converted SQL is the converter's: typing there says so. }
procedure TConvertWindow.ConvertedKeyPress(Sender: TObject; var Key: Char);
begin
  if Key >= ' ' then
  begin
    FSummary.Caption := 'Converted SQL is read-only. Edit the Original SQL on the left; the conversion follows.';
  end;
end;

procedure TConvertWindow.CopyOriginalClick(Sender: TObject);
begin
  Clipboard.AsText := FBefore.Text;
  FSummary.Caption := 'Copied the Original SQL, as it stands here. ' + FSummaryText + '.';
end;

{ Import from File...: a file's SQL becomes the Original SQL, as one edit
  (Undo brings back what was there). The file is only read. }
procedure TConvertWindow.ImportClick(Sender: TObject);
var
  D: TOpenDialog;
  L: TStringList;
begin
  if FBusy or FRunning or FBefore.ReadOnly then
  begin
    Exit;
  end;
  D := TOpenDialog.Create(Self);
  L := TStringList.Create;
  try
    D.Title := 'Import the Original SQL from a File';
    D.Filter := 'SQL files (*.sql)|*.sql|All files|*';
    D.Options := D.Options + [ofFileMustExist];
    if FImportedFile <> '' then
    begin
      D.InitialDir := ExtractFileDir(FImportedFile);
    end
    else if FSetup.OrigFile <> '' then
    begin
      D.InitialDir := ExtractFileDir(FSetup.OrigFile);
    end;
    if not D.Execute then
    begin
      Exit;
    end;
    try
      L.LoadFromFile(D.FileName);
    except
      on E: Exception do
      begin
        FSummary.Caption := 'Could not read ' + D.FileName + ': ' + E.Message;
        Exit;
      end;
    end;
    FBefore.BeginUndoBlock;
    try
      FBefore.SelectAll;
      FBefore.SelText := L.Text;
    finally
      FBefore.EndUndoBlock;
    end;
    FBefore.CaretXY := Point(1, 1);
    FBefore.TopLine := 1;
    FImportedFile := D.FileName;
    FBaseText := FBefore.Text;
    // converted now, not a moment later
    FEditTimer.Enabled := False;
    ConvertSource(0);
    FBefore.SetFocus;
  finally
    L.Free;
    D.Free;
  end;
end;

{ The top line while converting: what's being looked up, drawn at once. }
procedure TConvertWindow.JobProgress(const AText: string);
begin
  FSummary.Caption := AText;
  FSummary.Repaint;
end;

procedure TConvertWindow.RuleClick(Sender: TObject);
begin
  if not FRunning then
  begin
    Recompute;
  end;
end;

procedure TConvertWindow.FormatChange(Sender: TObject);
var
  K: Integer;
begin
  K := FFormatCombo.ItemIndex;
  if (K < 0) or (K > High(FSetup.Profiles)) or not Assigned(FSetup.SetFormat) then
  begin
    Exit;
  end;
  FSetup.SetFormat(FSetup.Profiles[K].Opt);
  if not FRunning then
  begin
    Recompute;
  end;
end;

{ Picking from a schema's drop-down ticks its box (which converts again). }
procedure TConvertWindow.NameSelected(Sender: TObject);
var
  I: Integer;
begin
  if FFillingNames then
  begin
    Exit;
  end;
  for I := 0 to High(FNameCombos) do
  begin
    if FNameCombos[I] = Sender then
    begin
      if not FNameChecks[I].Checked then
      begin
        FNameChecks[I].Checked := True;   // its OnClick converts again
      end
      else if not FRunning then
      begin
        Recompute;
      end;
    end;
  end;
end;

{ GTK doesn't always say Select for a pick from the list: a change to one
  of the list's items counts as a pick (typing waits for Enter or leaving). }
procedure TConvertWindow.NameChanged(Sender: TObject);
begin
  if not FFillingNames and ((Sender as TComboBox).Items.IndexOf((Sender as TComboBox).Text) >= 0) then
  begin
    NameSelected(Sender);
  end;
end;

{ A name typed in: used when the box is ticked. }
procedure TConvertWindow.NameEdited(Sender: TObject);
var
  I: Integer;
begin
  for I := 0 to High(FNameCombos) do
  begin
    if (FNameCombos[I] = Sender) and FNameChecks[I].Checked and not FRunning then
    begin
      Recompute;
    end;
  end;
end;

{ Reads the PostgreSQL (to) connection's schemas and search_path, once per
  connection picked (not while its tab runs a query). }
procedure TConvertWindow.ReadToInfo;
var
  K: Integer;
  Tg: TpgnCompareTarget;
begin
  K := ToTarget;
  if K = FToInfoFor then
  begin
    Exit;
  end;
  FToInfoFor := K;
  FToSchemas := nil;
  FToPath := nil;
  FToWhyNot := '';
  if K < 0 then
  begin
    FToWhyNot := 'no PostgreSQL connection to check them on';
    Exit;
  end;
  Tg := FSetup.ToTargets[K];
  if Assigned(Tg.IsBusy) and Tg.IsBusy() then
  begin
    FToWhyNot := Tg.Caption + ' is running a query, so it wasn''t checked';
    FToInfoFor := -2;   // asked again next time
    Exit;
  end;
  try
    FToSchemas := Tg.Adapter.ListSchemas(False);
    FToPath := Tg.Adapter.SearchPath;
  except
    on E: Exception do
    begin
      FToWhyNot := 'couldn''t check ' + Tg.Caption + ': ' + E.Message;
    end;
  end;
end;

{ Each schema's drop-down: Remove, then the PostgreSQL connection's schemas
  (what was typed stays). }
procedure TConvertWindow.FillNameCombos;
var
  I, K: Integer;
  Txt: string;
begin
  if Length(FNameCombos) = 0 then
  begin
    Exit;
  end;
  ReadToInfo;
  FFillingNames := True;
  try
    for I := 0 to High(FNameCombos) do
    begin
      Txt := FNameCombos[I].Text;
      FNameCombos[I].Items.BeginUpdate;
      try
        FNameCombos[I].Items.Clear;
        FNameCombos[I].Items.Add(RemoveName);
        for K := 0 to High(FToSchemas) do
        begin
          FNameCombos[I].Items.Add(FToSchemas[K]);
        end;
      finally
        FNameCombos[I].Items.EndUpdate;
      end;
      FNameCombos[I].Text := Txt;
    end;
  finally
    FFillingNames := False;
  end;
end;

function FindName(const AList: TpgnStringArray; const AName: string): Integer;
var
  K: Integer;
begin
  // an exact match first (PostgreSQL names are case-sensitive), then any case
  for K := 0 to High(AList) do
  begin
    if AList[K] = AName then
    begin
      Result := K;
      Exit;
    end;
  end;
  for K := 0 to High(AList) do
  begin
    if SameText(AList[K], AName) then
    begin
      Result := K;
      Exit;
    end;
  end;
  Result := -1;
end;

{ What a ticked schema becomes: '' removes it; a name typed in a different
  case from a schema on the connection takes the connection's spelling. }
function TConvertWindow.NameTarget(AIndex: Integer): string;
var
  K: Integer;
begin
  Result := Trim(FNameCombos[AIndex].Text);
  if (Result = '') or SameText(Result, RemoveName) then
  begin
    Result := '';
    Exit;
  end;
  K := FindName(FToSchemas, Result);
  if K >= 0 then
  begin
    Result := FToSchemas[K];
  end;
end;

{ For each schema removed or renamed: what the PostgreSQL connection has. }
procedure TConvertWindow.AddSchemaChecks(ALines: TStrings);
var
  I, K, P: Integer;
  Nm, Tgt, Cap, Path, Line: string;
  Any: Boolean;
begin
  Any := False;
  for I := 0 to High(FNameChecks) do
  begin
    if not FNameChecks[I].Checked then
    begin
      Continue;
    end;
    if not Any then
    begin
      ReadToInfo;
      if FToWhyNot <> '' then
      begin
        ALines.Add('Schema names: ' + FToWhyNot + '.');
        Exit;
      end;
      Cap := FSetup.ToTargets[ToTarget].Caption;
      ALines.Add('Schema names, checked on ' + Cap + ':');
      Path := '';
      for K := 0 to High(FToPath) do
      begin
        if Path <> '' then
        begin
          Path := Path + ', ';
        end;
        Path := Path + FToPath[K];
      end;
      if Path = '' then
      begin
        Path := 'empty';
      end;
      Any := True;
    end;
    Nm := FNameList[I];
    Tgt := NameTarget(I);
    if Tgt = '' then
    begin
      K := FindName(FToSchemas, Nm);
      Line := '  ' + Nm + ' removed: ';
      if K < 0 then
      begin
        Line := Line + 'there''s no ' + LowerCase(Nm) + ' schema there, so the names are looked up in ' +
          'its search_path (' + Path + ').';
      end
      else
      begin
        P := FindName(FToPath, FToSchemas[K]);
        if P < 0 then
        begin
          Line := Line + FToSchemas[K] + ' is there but not in its search_path, so the names would be ' +
            'looked up in ' + Path + ' instead. Keep the name, or add ' + FToSchemas[K] + ' to search_path.';
        end
        else if P = 0 then
        begin
          Line := Line + FToSchemas[K] + ' is there and first in its search_path (' + Path + '), so ' +
            'PostgreSQL finds the names there.';
        end
        else
        begin
          Line := Line + FToSchemas[K] + ' is there and in its search_path (' + Path + '), but a table or ' +
            'function of the same name earlier in the path would be used first.';
        end;
      end;
    end
    else
    begin
      Line := '  ' + Nm + ' changed to ' + SchemaPrefixText(Tgt) + ': ';
      if FindName(FToSchemas, Tgt) >= 0 then
      begin
        Line := Line + 'there''s a ' + Tgt + ' schema there.';
      end
      else
      begin
        Line := Line + 'there''s no ' + Tgt + ' schema there.';
      end;
    end;
    ALines.Add(Line);
  end;
end;

procedure SetBadge(ABadge: TLabel; const ATargets: TpgnCompareTargets; AIndex: Integer);
var
  E: TpgnEnvironment;
  Look: TpgnEnvLook;
begin
  if (AIndex < 0) or (AIndex > High(ATargets)) then
  begin
    ABadge.Visible := False;
    Exit;
  end;
  E := ATargets[AIndex].Env;
  // the word, not only the color
  ABadge.Visible := E <> enNone;
  Look := EnvironmentLook(E);
  ABadge.Caption := ' ' + EnvironmentShort[E] + ' ';
  ABadge.Color := Look.Back;
  ABadge.Font.Color := Look.Text;
end;

procedure TConvertWindow.ShowBadges;
begin
  SetBadge(FFromBadge, FSetup.FromTargets, FromTarget);
  SetBadge(FToBadge, FSetup.ToTargets, ToTarget);
end;

{ A connection drop-down's lines: the sessions open, or a line saying
  there's none, then Connect... }
procedure TConvertWindow.FillConnCombo(ACombo: TComboBox; const ATargets: TpgnCompareTargets;
  const ANone: string; ASelect: Integer);
var
  K: Integer;
begin
  ACombo.Items.BeginUpdate;
  try
    ACombo.Items.Clear;
    for K := 0 to High(ATargets) do
    begin
      ACombo.Items.Add(ATargets[K].Caption);
    end;
    if Length(ATargets) = 0 then
    begin
      ACombo.Items.Add(ANone);
    end;
    if Assigned(FSetup.Connect) then
    begin
      ACombo.Items.Add(ConnectLine);
    end;
  finally
    ACombo.Items.EndUpdate;
  end;
  ACombo.ItemIndex := Max(0, Min(ASelect, Max(0, High(ATargets))));
  ACombo.Enabled := (Length(ATargets) > 0) or Assigned(FSetup.Connect);
end;

{ Connect... was picked: a saved connection is opened and becomes the
  drop-down's pick. Canceled, the drop-down goes back to what it said. }
function TConvertWindow.ConnectFrom(ACombo: TComboBox): Boolean;
var
  Tg: TpgnCompareTarget;
  Oracle: Boolean;
  K, N: Integer;
begin
  Oracle := ACombo = FFromCombo;
  Result := FSetup.Connect(Oracle, Tg);
  if not Result then
  begin
    if Oracle then
    begin
      ACombo.ItemIndex := FLastFrom;
    end
    else
    begin
      ACombo.ItemIndex := FLastTo;
    end;
    Exit;
  end;
  if Oracle then
  begin
    // a session already in the list is picked, not listed twice
    N := -1;
    for K := 0 to High(FSetup.FromTargets) do
    begin
      if FSetup.FromTargets[K].Adapter = Tg.Adapter then
      begin
        N := K;
      end;
    end;
    if N < 0 then
    begin
      N := Length(FSetup.FromTargets);
      SetLength(FSetup.FromTargets, N + 1);
      FSetup.FromTargets[N] := Tg;
    end;
    if FSetup.LookupFrom = '' then
    begin
      FSetup.LookupFrom := Tg.Caption;   // functions and columns are looked up there from now on
    end;
    FillConnCombo(FFromCombo, FSetup.FromTargets, FFromNone, N);
  end
  else
  begin
    N := -1;
    for K := 0 to High(FSetup.ToTargets) do
    begin
      if FSetup.ToTargets[K].Adapter = Tg.Adapter then
      begin
        N := K;
      end;
    end;
    if N < 0 then
    begin
      N := Length(FSetup.ToTargets);
      SetLength(FSetup.ToTargets, N + 1);
      FSetup.ToTargets[N] := Tg;
    end;
    FillConnCombo(FToCombo, FSetup.ToTargets, FToNone, N);
    FToInfoFor := -2;   // its schemas and search_path are read again
  end;
end;

procedure TConvertWindow.ConnChange(Sender: TObject);
var
  I: Integer;
  C: TComboBox;
begin
  if (Sender is TComboBox) and Assigned(FSetup.Connect) then
  begin
    C := TComboBox(Sender);
    if (C.ItemIndex >= 0) and (C.Items[C.ItemIndex] = ConnectLine) then
    begin
      if FBusy or FRunning then
      begin
        Exit;
      end;
      if not ConnectFrom(C) then
      begin
        Exit;
      end;
      if C = FFromCombo then
      begin
        // Oracle is there now: functions and columns can be looked up
        FLastFrom := FFromCombo.ItemIndex;
        ShowBadges;
        FEditTimer.Enabled := False;
        ConvertSource(0);
        Exit;
      end;
    end;
  end;
  FLastFrom := FFromCombo.ItemIndex;
  FLastTo := FToCombo.ItemIndex;
  ShowBadges;
  FCompareAll.Visible := False;
  FillNameCombos;
  // the schema checks are against the PostgreSQL connection: say them again
  for I := 0 to High(FNameChecks) do
  begin
    if FNameChecks[I].Checked and not FRunning then
    begin
      Recompute;
      Exit;
    end;
  end;
  CompareState;
end;

{ What Run Both and Compare can run now, and why not when it can't. }
procedure TConvertWindow.CompareState;
var
  Why: string;
  Before, After: TpgnStringArray;
begin
  Why := '';
  FRunBefore := '';
  FRunAfter := '';
  if ToTarget < 0 then
  begin
    Why := 'choose a PostgreSQL connection to test on (Connect... in the PostgreSQL list opens one).';
  end
  else
  begin
    Before := StatementList(FBeforeText, sdOracle);
    After := StatementList(FAfterText, sdOracle);
    if (Length(Before) <> 1) or (Length(After) <> 1) then
    begin
      Why := 'it compares one query at a time: the Original SQL needs to be a single SELECT statement.';
    end
    else if not StatementOnlyReads(Before[0]) or not StatementOnlyReads(After[0]) or
      (FirstKeyword(Before[0]) <> 'SELECT') then
    begin
      Why := 'only a SELECT is run.';
    end
    else
    begin
      FRunBefore := Before[0];
      FRunAfter := After[0];
    end;
  end;
  FCompare.Enabled := (Why = '') and not FRunning;
  if FRunning then
  begin
    Exit;
  end;
  if Why <> '' then
  begin
    FResult.Caption := 'Run Both and Compare isn''t available: ' + Why;
  end
  else if FromTarget < 0 then
  begin
    FResult.Caption := 'Runs the converted SQL on PostgreSQL (no Oracle connection open, so the original ' +
      'isn''t run). SELECT only; the first ' + IntToStr(ShownRows) + ' rows are shown.';
  end
  else
  begin
    FResult.Caption := 'Runs the original on Oracle and the converted SQL on PostgreSQL (SELECT only) and ' +
      'compares the rows, ignoring their order. Respects the row limit (' + FormatFloat('#,##0', FRowLimit) +
      '); the first ' + IntToStr(ShownRows) + ' rows of each are shown.';
  end;
end;

{ Converts with the ticked rules and refreshes everything that depends on
  the result: the After side, notes, summary, what Compare runs. }
{ The boxes as they stand, into the store that outlives them. }
procedure TConvertWindow.SaveTicks;
var
  R: TpgnConvRule;
  I, K: Integer;
begin
  for R := Low(TpgnConvRule) to High(TpgnConvRule) do
  begin
    if FChecks[R] <> nil then
    begin
      FTickKnown[R] := True;
      FTickOn[R] := FChecks[R].Checked;
    end;
  end;
  for I := 0 to High(FSchemaChecks) do
  begin
    K := FFuncOff.IndexOf(FSchemaNames[I]);
    if FSchemaChecks[I].Checked and (K >= 0) then
    begin
      FFuncOff.Delete(K);
    end
    else if not FSchemaChecks[I].Checked and (K < 0) then
    begin
      FFuncOff.Add(FSchemaNames[I]);
    end;
  end;
  for I := 0 to High(FNameChecks) do
  begin
    FNameText.Values[FNameList[I]] := FNameCombos[I].Text;
    K := FNameOn.IndexOfName(FNameList[I]);
    if K >= 0 then
    begin
      FNameOn.Delete(K);
    end;
    if FNameChecks[I].Checked then
    begin
      FNameOn.Add(FNameList[I] + '=' + NameTarget(I));
    end;
  end;
end;

{ What the conversion does, from the stored ticks: a rule never shown yet
  starts as its box would (the usual ones on). }
procedure TConvertWindow.TicksToJob;
var
  R: TpgnConvRule;
  Defaults: TpgnConvRules;
begin
  Defaults := DefaultConvRules;
  FJob.Rules := [cfFunctions];
  for R := Low(TpgnConvRule) to High(TpgnConvRule) do
  begin
    if (FTickKnown[R] and FTickOn[R]) or (not FTickKnown[R] and (R in Defaults)) then
    begin
      Include(FJob.Rules, R);
    end;
  end;
  FJob.SkipSchemas.Assign(FFuncOff);
  FJob.SchemaMap.Assign(FNameOn);
end;

procedure TConvertWindow.Recompute;
begin
  if FBusy then
  begin
    Exit;
  end;
  SaveTicks;
  TicksToJob;
  FBusy := True;
  Screen.Cursor := crHourGlass;
  try
    FAfterText := FSetup.Convert(FJob);
  finally
    Screen.Cursor := crDefault;
    FBusy := False;
  end;
  ShowConverted;
end;

{ Everything that shows the conversion just made: the log, After, the
  summary, what Run Both runs. }
procedure TConvertWindow.ShowConverted;
var
  R: TpgnConvRule;
  Lines: TStringList;
  Changes, Marks, PgOnly, I: Integer;
  F: TpgnConvFunc;
  Any: Boolean;
begin
  // what the PostgreSQL connection has, in the log and the report
  AddSchemaChecks(FJob.Notes);
  Changes := FJob.AppliedIn(cgSame) + FJob.AppliedIn(cgChanges) + FJob.SchemaChanges;
  PgOnly := FJob.AppliedIn(cgPgOnly);
  Marks := FJob.AppliedIn(cgFlag);
  Lines := TStringList.Create;
  try
    Lines.AddStrings(FJob.Notes);
    if Lines.Count = 0 then
    begin
      Any := (Length(FJob.Funcs) > 0) or (Length(FJob.Schemas) > 0);
      for R := Low(TpgnConvRule) to High(TpgnConvRule) do
      begin
        if FJob.Counts[R] > 0 then
        begin
          Any := True;
        end;
      end;
      if Any then
      begin
        Lines.Add('Nothing changed: tick a rule on the left.');
      end
      else
      begin
        Lines.Add('Nothing Oracle-only found: it should run on PostgreSQL as it is.');
      end;
    end;
    if Length(FJob.Funcs) > 0 then
    begin
      Lines.Add('');
      if FSetup.LookupFrom <> '' then
      begin
        Lines.Add('Stored functions (from ' + FSetup.LookupFrom + '; data dictionary only, never source code):');
      end
      else
      begin
        Lines.Add('Stored functions (no Oracle connection: not looked up):');
      end;
      for I := 0 to High(FJob.Funcs) do
      begin
        F := FJob.Funcs[I];
        if F.Info.Found then
        begin
          Lines.Add('  ' + F.Name + ' (' + IntToStr(F.Calls) + ' call(s)): ' + LowerCase(F.Info.Kind) +
            IfThen(F.Info.PackageName <> '', ' in package ' + F.Info.Owner + '.' + F.Info.PackageName, ' in ' +
            F.Info.Owner) + IfThen(F.Info.ReturnType <> '', ', returns ' + F.Info.ReturnType, '') + '; (' +
            F.Info.Params + ')' + IfThen(F.Info.Overloads > 1, '; ' + IntToStr(F.Info.Overloads) + ' versions', '') +
            '; ' + F.Info.Status + ', changed ' + F.Info.LastChanged + '; reads ' + F.Info.Reads +
            IfThen(F.Info.Note <> '', '. ' + F.Info.Note, ''));
        end
        else
        begin
          Lines.Add('  ' + F.Name + ' (' + IntToStr(F.Calls) + ' call(s))' +
            IfThen(F.Info.Note <> '', ': ' + F.Info.Note, ''));
        end;
      end;
    end;
    FNotes.Lines.Assign(Lines);
  finally
    Lines.Free;
  end;
  FAfter.Text := FAfterText;
  FSummaryText := IntToStr(Changes) + ' change(s), ' + IntToStr(Marks) + ' marked TODO PG';
  if PgOnly > 0 then
  begin
    FSummaryText := FSummaryText + ', ' + IntToStr(PgOnly) + ' PostgreSQL only';
  end;
  FSummary.Caption := FSummaryText + ' (search for "TODO PG" to find them). Ticks apply to this SQL only. ' +
    'Your editor tab isn''t changed: Copy Converted SQL or Save Converted SQL As takes the result.';
  FCompareAll.Visible := False;
  CompareState;
end;

{ The two grids keep their share of the width as the window changes size. }
procedure TConvertWindow.GridsResize(Sender: TObject);
begin
  if FGridShare <= 0 then
  begin
    FGridShare := 0.5;
  end;
  FGridAP.Width := Max(Scale96ToScreen(80), Round((FGridsP.ClientWidth - Scale96ToScreen(24)) * FGridShare));
end;

procedure TConvertWindow.GridSplitMoved(Sender: TObject);
begin
  if FGridsP.ClientWidth > 0 then
  begin
    FGridShare := FGridAP.Width / Max(1, FGridsP.ClientWidth - Scale96ToScreen(24));
  end;
end;

procedure TConvertWindow.CopyClick(Sender: TObject);
begin
  Clipboard.AsText := FAfterText;
  FSummary.Caption := 'Copied the Converted SQL. ' + FSummaryText + '.';
end;

{ Always a new file: the tab's own file is never written over. }
procedure TConvertWindow.SaveAsClick(Sender: TObject);
var
  D: TSaveDialog;
  L: TStringList;
  Target: string;
begin
  D := TSaveDialog.Create(Self);
  try
    D.Title := 'Save the Converted SQL As';
    D.Filter := 'SQL files (*.sql)|*.sql|All files|*';
    D.DefaultExt := 'sql';
    D.Options := D.Options + [ofOverwritePrompt];
    if FImportedFile <> '' then
    begin
      D.InitialDir := ExtractFileDir(FImportedFile);
      D.FileName := ChangeFileExt(ExtractFileName(FImportedFile), '') + '_pg.sql';
    end
    else if FSetup.OrigFile <> '' then
    begin
      D.InitialDir := ExtractFileDir(FSetup.OrigFile);
      D.FileName := ChangeFileExt(ExtractFileName(FSetup.OrigFile), '') + '_pg.sql';
    end
    else
    begin
      D.FileName := 'converted_pg.sql';
    end;
    repeat
      if not D.Execute then
      begin
        Exit;
      end;
      Target := D.FileName;
      if ((FSetup.OrigFile <> '') and SameText(ExpandFileName(Target), ExpandFileName(FSetup.OrigFile))) or
        ((FImportedFile <> '') and SameText(ExpandFileName(Target), ExpandFileName(FImportedFile))) then
      begin
        MessageDlg('Save As', 'That''s the original file. Pagona never saves over it: choose another name.',
          mtInformation, [mbOK], 0);
        Target := '';
      end;
    until Target <> '';
    L := TStringList.Create;
    try
      L.Text := FAfterText;
      L.WriteBOM := False;
      L.SaveToFile(Target, TEncoding.UTF8);
    finally
      L.Free;
    end;
    FSaved := Target;
    FSummary.Caption := 'Saved to ' + Target + '. ' + FSummaryText + '.';
  finally
    D.Free;
  end;
end;

procedure TConvertWindow.SaveReport(const AText, AExt, AFilter: string);
var
  D: TSaveDialog;
  L: TStringList;
begin
  D := TSaveDialog.Create(Self);
  try
    D.Title := 'Export Report';
    D.Filter := AFilter;
    D.DefaultExt := AExt;
    D.FileName := 'oracle-postgresql-compatibility.' + AExt;
    D.Options := D.Options + [ofOverwritePrompt];
    if not D.Execute then
    begin
      Exit;
    end;
    L := TStringList.Create;
    try
      L.Text := AText;
      L.WriteBOM := False;
      L.SaveToFile(D.FileName, TEncoding.UTF8);
    finally
      L.Free;
    end;
  finally
    D.Free;
  end;
end;

function ReportInfoOf(F: TConvertWindow): TpgnReportInfo;
begin
  Result.Source := F.FSetup.Source;
  if F.FImportedFile <> '' then
  begin
    Result.Source := F.FImportedFile;
  end;
  if F.FBeforeText <> F.FBaseText then
  begin
    Result.Source := Result.Source + ', edited in the Compatibility window';
  end;
  Result.Connection := F.FSetup.LookupFrom;
  Result.Converted := F.FAfterText;
end;

procedure TConvertWindow.ExportHtmlClick(Sender: TObject);
begin
  SaveReport(ConvertReportHtml(FJob, ReportInfoOf(Self)), 'html', 'Web page (*.html)|*.html|All files|*');
end;

procedure TConvertWindow.ExportCsvClick(Sender: TObject);
begin
  SaveReport(ConvertReportCsv(FJob, ReportInfoOf(Self)), 'csv', 'CSV (*.csv)|*.csv|All files|*');
end;

procedure ReviewConversion(AOwner: TComponent; const ASetup: TpgnReviewSetup; out ASaved, ASummary: string);
var
  F: TConvertWindow;
  Top, Mid, LeftP, RightP, Bottom, CmpP, NotesP, ExportP, GridsP, GA, GB, Host, RulesP, HeadP: TPanel;
  Split, HostSplit, GridSplit: TSplitter;
  NotesL, RulesL, L, FmtL: TLabel;
  M, I, X, BH, CmpH, NotesH, ExportH, GridsH: Integer;
  B: TButton;

  function Combo(AParent: TWinControl; AX, AW: Integer; const ATargets: TpgnCompareTargets; ADefault: Integer;
    const ANone: string): TComboBox;
  begin
    Result := TComboBox.Create(F);
    Result.Parent := AParent;
    Result.Style := csDropDownList;
    Result.SetBounds(AX, F.Scale96ToScreen(6), AW, Result.Height);
    Result.Constraints.MinWidth := AW;
    F.FillConnCombo(Result, ATargets, ANone, ADefault);
    Result.OnChange := @F.ConnChange;
  end;

  function Badge(AParent: TWinControl; AX: Integer): TLabel;
  begin
    Result := TLabel.Create(F);
    Result.Parent := AParent;
    Result.AutoSize := True;
    Result.Transparent := False;
    Result.Font.Style := [fsBold];
    Result.Left := AX;
    Result.Top := F.Scale96ToScreen(12);
  end;

  function GridSide(AParent: TWinControl; const ACaption: string; out ALabel: TLabel): TpgnResultGrid;
  begin
    ALabel := TLabel.Create(F);
    ALabel.Parent := AParent;
    ALabel.Align := alTop;
    ALabel.Caption := ACaption;
    ALabel.Font.Style := [fsBold];
    ALabel.BorderSpacing.Around := F.Scale96ToScreen(3);
    Result := TpgnResultGrid.Create(F);
    Result.Parent := AParent;
    Result.Align := alClient;
    Result.Dialect := sdOracle;
  end;

begin
  ASaved := '';
  ASummary := '';
  F := TConvertWindow.CreateNew(AOwner);
  try
    SmoothFont(F.Font);
    F.Caption := 'Oracle/PostgreSQL Compatibility: makes Oracle SQL that also runs on PostgreSQL';
    F.FSetup := ASetup;
    F.FBeforeText := ASetup.Before;
    F.FJob := TpgnConvJob.Create;
    F.Position := poOwnerFormCenter;
    F.Width := F.Scale96ToScreen(1320);
    F.Height := Min(F.Scale96ToScreen(960), Screen.WorkAreaHeight - F.Scale96ToScreen(20));
    F.Color := clPgnSurface;
    F.OnCloseQuery := @F.FormCloseQuery;
    F.FRowLimit := ASetup.RowLimit;
    M := F.Scale96ToScreen(8);

    Top := TPanel.Create(F);
    Top.Parent := F;
    Top.Align := alTop;
    Top.BevelOuter := bvNone;
    Top.Caption := '';
    Top.Height := F.Scale96ToScreen(40);
    F.FSummary := TLabel.Create(F);
    F.FSummary.Parent := Top;
    F.FSummary.Align := alClient;
    F.FSummary.Layout := tlCenter;
    F.FSummary.BorderSpacing.Left := M;
    F.FSummary.WordWrap := True;

    // the lower half, laid out by hand: notes, export, connections and
    // result line, the two grids, the buttons
    NotesH := F.Scale96ToScreen(110);
    ExportH := F.Scale96ToScreen(38);
    CmpH := F.Scale96ToScreen(84);
    GridsH := F.Scale96ToScreen(230);
    BH := F.Scale96ToScreen(46);
    Host := TPanel.Create(F);
    Host.Parent := F;
    Host.Align := alBottom;
    Host.BevelOuter := bvNone;
    Host.Caption := '';
    Host.Height := NotesH + ExportH + CmpH + GridsH + BH;
    Host.Constraints.MinHeight := NotesH + ExportH + CmpH + F.Scale96ToScreen(120) + BH;
    HostSplit := TSplitter.Create(F);
    HostSplit.Parent := F;
    HostSplit.Align := alBottom;
    HostSplit.Top := 0;

    NotesP := TPanel.Create(F);
    NotesP.Parent := Host;
    NotesP.BevelOuter := bvNone;
    NotesP.Caption := '';
    NotesP.SetBounds(0, 0, Host.ClientWidth, NotesH);
    NotesP.Anchors := [akLeft, akTop, akRight];
    NotesL := TLabel.Create(F);
    NotesL.Parent := NotesP;
    NotesL.Align := alTop;
    NotesL.Caption := 'What was done';
    NotesL.Font.Style := [fsBold];
    NotesL.BorderSpacing.Around := F.Scale96ToScreen(4);
    F.FNotes := TMemo.Create(F);
    F.FNotes.Parent := NotesP;
    F.FNotes.Align := alClient;
    F.FNotes.ReadOnly := True;
    F.FNotes.ScrollBars := ssAutoBoth;
    F.FNotes.WordWrap := False;
    F.FNotes.BorderSpacing.Left := M;
    F.FNotes.BorderSpacing.Right := M;

    // export, right under the log
    ExportP := TPanel.Create(F);
    ExportP.Parent := Host;
    ExportP.BevelOuter := bvNone;
    ExportP.Caption := '';
    ExportP.SetBounds(0, NotesH, Host.ClientWidth, ExportH);
    ExportP.Anchors := [akLeft, akTop, akRight];
    B := TButton.Create(F);
    B.Parent := ExportP;
    B.Caption := 'Export HTML...';
    B.Hint := 'One web page to read, print or send: what was done, every TODO PG, the functions called';
    B.ShowHint := True;
    B.SetBounds(M, F.Scale96ToScreen(5), F.Scale96ToScreen(130), F.Scale96ToScreen(28));
    B.OnClick := @F.ExportHtmlClick;
    B := TButton.Create(F);
    B.Parent := ExportP;
    B.Caption := 'Export CSV...';
    B.Hint := 'One row per finding, for a spreadsheet';
    B.ShowHint := True;
    B.SetBounds(M + F.Scale96ToScreen(138), F.Scale96ToScreen(5), F.Scale96ToScreen(130), F.Scale96ToScreen(28));
    B.OnClick := @F.ExportCsvClick;

    // the connections, Run Both and Compare, and what it found
    CmpP := TPanel.Create(F);
    CmpP.Parent := Host;
    CmpP.BevelOuter := bvNone;
    CmpP.Caption := '';
    CmpP.SetBounds(0, NotesH + ExportH, Host.ClientWidth, CmpH);
    CmpP.Anchors := [akLeft, akTop, akRight];
    X := M;
    L := TLabel.Create(F);
    L.Parent := CmpP;
    L.Caption := 'Oracle (from):';
    L.SetBounds(X, F.Scale96ToScreen(12), F.Scale96ToScreen(90), L.Height);
    Inc(X, F.Scale96ToScreen(94));
    F.FFromNone := '(no Oracle connection open)';
    F.FToNone := '(no PostgreSQL connection open)';
    F.FFromCombo := Combo(CmpP, X, F.Scale96ToScreen(300), ASetup.FromTargets, ASetup.DefaultFrom, F.FFromNone);
    F.FLastFrom := F.FFromCombo.ItemIndex;
    Inc(X, F.Scale96ToScreen(306));
    F.FFromBadge := Badge(CmpP, X);
    Inc(X, F.Scale96ToScreen(56));
    L := TLabel.Create(F);
    L.Parent := CmpP;
    L.Caption := 'PostgreSQL (to):';
    L.SetBounds(X, F.Scale96ToScreen(12), F.Scale96ToScreen(104), L.Height);
    Inc(X, F.Scale96ToScreen(108));
    F.FToCombo := Combo(CmpP, X, F.Scale96ToScreen(300), ASetup.ToTargets, ASetup.DefaultTo, F.FToNone);
    F.FLastTo := F.FToCombo.ItemIndex;
    Inc(X, F.Scale96ToScreen(306));
    F.FToBadge := Badge(CmpP, X);
    Inc(X, F.Scale96ToScreen(56));
    F.FCompare := TButton.Create(F);
    F.FCompare.Parent := CmpP;
    F.FCompare.Caption := 'Run Both and Compare';
    F.FCompare.SetBounds(X, F.Scale96ToScreen(4), F.Scale96ToScreen(170), F.Scale96ToScreen(28));
    F.FCompare.OnClick := @F.CompareClick;
    F.FCompareAll := TButton.Create(F);
    F.FCompareAll.Parent := CmpP;
    F.FCompareAll.Caption := 'Compare All Rows';
    F.FCompareAll.SetBounds(X + F.Scale96ToScreen(176), F.Scale96ToScreen(4), F.Scale96ToScreen(140),
      F.Scale96ToScreen(28));
    F.FCompareAll.OnClick := @F.CompareAllClick;
    F.FCompareAll.Visible := False;
    F.FStop := TButton.Create(F);
    F.FStop.Parent := CmpP;
    F.FStop.Caption := 'Stop';
    F.FStop.SetBounds(X + F.Scale96ToScreen(176), F.Scale96ToScreen(4), F.Scale96ToScreen(80), F.Scale96ToScreen(28));
    F.FStop.OnClick := @F.StopClick;
    F.FStop.Visible := False;
    F.FResult := TLabel.Create(F);
    F.FResult.Parent := CmpP;
    F.FResult.AutoSize := False;
    F.FResult.WordWrap := True;
    F.FResult.Anchors := [akLeft, akTop, akRight];
    F.FResult.SetBounds(M, F.Scale96ToScreen(40), CmpP.ClientWidth - 2 * M, CmpH - F.Scale96ToScreen(42));

    // the two results, side by side
    GridsP := TPanel.Create(F);
    GridsP.Parent := Host;
    GridsP.BevelOuter := bvNone;
    GridsP.Caption := '';
    GridsP.SetBounds(0, NotesH + ExportH + CmpH, Host.ClientWidth, GridsH);
    GridsP.Anchors := [akLeft, akTop, akRight, akBottom];
    GA := TPanel.Create(F);
    GA.Parent := GridsP;
    GA.Align := alLeft;
    GA.Width := Host.ClientWidth div 2;
    GA.BevelOuter := bvNone;
    GA.Caption := '';
    GA.BorderSpacing.Left := M;
    GridSplit := TSplitter.Create(F);
    GridSplit.Parent := GridsP;
    GridSplit.Align := alLeft;
    GridSplit.Left := GA.Width + M + 1;
    GridSplit.OnMoved := @F.GridSplitMoved;
    F.FGridsP := GridsP;
    F.FGridAP := GA;
    F.FGridShare := 0.5;
    GridsP.OnResize := @F.GridsResize;
    GB := TPanel.Create(F);
    GB.Parent := GridsP;
    GB.Align := alClient;
    GB.BevelOuter := bvNone;
    GB.Caption := '';
    GB.BorderSpacing.Right := M;
    F.FGridA := GridSide(GA, 'Oracle: the original (first ' + IntToStr(ShownRows) + ' rows)', F.FGridALabel);
    F.FGridB := GridSide(GB, 'PostgreSQL: the converted SQL (first ' + IntToStr(ShownRows) + ' rows)', F.FGridBLabel);

    Bottom := TPanel.Create(F);
    Bottom.Parent := Host;
    Bottom.BevelOuter := bvNone;
    Bottom.Caption := '';
    Bottom.SetBounds(0, NotesH + ExportH + CmpH + GridsH, Host.ClientWidth, BH);
    Bottom.Anchors := [akLeft, akRight, akBottom];
    F.FCopyBtn := TButton.Create(F);
    F.FCopyBtn.Parent := Bottom;
    F.FCopyBtn.Caption := 'Copy Converted SQL';
    F.FCopyBtn.Hint := 'Copies the Converted SQL';
    F.FCopyBtn.ShowHint := True;
    F.FCopyBtn.SetBounds(M, F.Scale96ToScreen(9), F.Scale96ToScreen(160), F.Scale96ToScreen(28));
    F.FCopyBtn.OnClick := @F.CopyClick;
    F.FSaveBtn := TButton.Create(F);
    F.FSaveBtn.Parent := Bottom;
    F.FSaveBtn.Caption := 'Save Converted SQL As...';
    F.FSaveBtn.Hint := 'Saves the Converted SQL to a new file (never over the original)';
    F.FSaveBtn.ShowHint := True;
    F.FCopyOrigBtn := TButton.Create(F);
    F.FCopyOrigBtn.Parent := Bottom;
    F.FCopyOrigBtn.Caption := 'Copy Original SQL';
    F.FCopyOrigBtn.Hint := 'Copies the Original SQL as it stands here, with your edits';
    F.FCopyOrigBtn.ShowHint := True;
    F.FCopyOrigBtn.SetBounds(M + F.Scale96ToScreen(376), F.Scale96ToScreen(9), F.Scale96ToScreen(150),
      F.Scale96ToScreen(28));
    F.FCopyOrigBtn.OnClick := @F.CopyOriginalClick;
    F.FSaveBtn.SetBounds(M + F.Scale96ToScreen(168), F.Scale96ToScreen(9), F.Scale96ToScreen(200),
      F.Scale96ToScreen(28));
    F.FSaveBtn.OnClick := @F.SaveAsClick;
    F.FCloseBtn := TButton.Create(F);
    F.FCloseBtn.Parent := Bottom;
    F.FCloseBtn.Caption := 'Close';
    F.FCloseBtn.ModalResult := mrClose;
    F.FCloseBtn.Cancel := True;
    F.FCloseBtn.Anchors := [akTop, akRight];
    F.FCloseBtn.SetBounds(Bottom.ClientWidth - F.Scale96ToScreen(100) - M, F.Scale96ToScreen(9),
      F.Scale96ToScreen(100), F.Scale96ToScreen(28));

    // the rules found, on the left
    RulesP := TPanel.Create(F);
    RulesP.Parent := F;
    RulesP.Align := alLeft;
    RulesP.Width := F.Scale96ToScreen(370);
    RulesP.BevelOuter := bvNone;
    RulesP.Caption := '';
    RulesL := TLabel.Create(F);
    RulesL.Parent := RulesP;
    RulesL.Align := alTop;
    RulesL.Caption := 'Rules found in this SQL';
    RulesL.Font.Style := [fsBold];
    RulesL.BorderSpacing.Around := F.Scale96ToScreen(4);
    // filled by the first conversion, once the window shows
    F.FRulesP := RulesP;

    // before | after
    Mid := TPanel.Create(F);
    Mid.Parent := F;
    Mid.Align := alClient;
    Mid.BevelOuter := bvNone;
    Mid.Caption := '';
    LeftP := TPanel.Create(F);
    LeftP.Parent := Mid;
    LeftP.Align := alLeft;
    LeftP.Width := F.Scale96ToScreen(460);
    LeftP.BevelOuter := bvNone;
    LeftP.Caption := '';
    Split := TSplitter.Create(F);
    Split.Parent := Mid;
    Split.Align := alLeft;
    Split.Left := LeftP.Width + 1;
    RightP := TPanel.Create(F);
    RightP.Parent := Mid;
    RightP.Align := alClient;
    RightP.BevelOuter := bvNone;
    RightP.Caption := '';
    F.FFuncOff := TStringList.Create;
    F.FFuncOff.CaseSensitive := False;
    F.FNameOn := TStringList.Create;
    F.FNameOn.CaseSensitive := False;
    F.FNameText := TStringList.Create;
    F.FNameText.CaseSensitive := False;
    F.FEditTimer := TTimer.Create(F);
    F.FEditTimer.Enabled := False;
    F.FEditTimer.Interval := 900;
    F.FEditTimer.OnTimer := @F.EditTimerTick;
    // the Original SQL can be edited here (the editor tab is never changed);
    // the Converted SQL is the converter's alone
    F.FBefore := F.MakeEditor(LeftP, 'Original SQL  (edit here)', F.FHlBefore, ASetup.FontSize, ASetup.Theme,
      HeadP);
    F.FBefore.ReadOnly := not Assigned(ASetup.SetSource);
    F.FBaseText := ASetup.Before;
    if not F.FBefore.ReadOnly then
    begin
      F.FImportBtn := TButton.Create(F);
      F.FImportBtn.Parent := HeadP;
      F.FImportBtn.Caption := 'Import from File...';
      F.FImportBtn.Hint := 'Brings a file''s SQL into the Original SQL (Ctrl+O). The file is only read; ' +
        'Undo brings back what was here.';
      F.FImportBtn.ShowHint := True;
      F.FImportBtn.Width := F.Scale96ToScreen(140);
      F.FImportBtn.Align := alLeft;
      F.FImportBtn.Left := F.Scale96ToScreen(2000);   // after the caption
      F.FImportBtn.BorderSpacing.Top := F.Scale96ToScreen(2);
      F.FImportBtn.BorderSpacing.Bottom := F.Scale96ToScreen(2);
      F.FImportBtn.OnClick := @F.ImportClick;
    end;
    F.FBefore.OnChange := @F.OriginalChange;
    F.FBefore.OnKeyDown := @F.OriginalKeyDown;
    F.FAfter := F.MakeEditor(RightP, 'Converted SQL  (read-only)', F.FHlAfter,
      ASetup.FontSize, ASetup.Theme, HeadP);
    F.FAfter.ReadOnly := True;
    F.FAfter.Color := clPgnSurface;   // a quiet cue; the caption says it in words
    F.FAfter.OnKeyPress := @F.ConvertedKeyPress;
    // the format profile After is laid out with: the same list as the Format window
    if Assigned(ASetup.SetFormat) and (Length(ASetup.Profiles) > 0) then
    begin
      FmtL := TLabel.Create(F);
      FmtL.Parent := HeadP;
      FmtL.Align := alLeft;
      FmtL.Layout := tlCenter;
      FmtL.Caption := 'Format:';
      FmtL.Left := F.Scale96ToScreen(2000);   // after the caption
      FmtL.BorderSpacing.Right := F.Scale96ToScreen(4);
      F.FFormatCombo := TComboBox.Create(F);
      F.FFormatCombo.Parent := HeadP;
      F.FFormatCombo.Style := csDropDownList;
      for I := 0 to High(ASetup.Profiles) do
      begin
        F.FFormatCombo.Items.Add(ProfileCaption(ASetup.Profiles[I]));
      end;
      F.FFormatCombo.ItemIndex := Max(0, Min(ASetup.ProfileIndex, High(ASetup.Profiles)));
      F.FFormatCombo.Hint := 'The format profile the converted SQL is laid out with (this window only)';
      F.FFormatCombo.ShowHint := True;
      F.FFormatCombo.Width := F.Scale96ToScreen(220);
      F.FFormatCombo.Align := alLeft;
      F.FFormatCombo.Left := F.Scale96ToScreen(3000);
      F.FFormatCombo.BorderSpacing.Top := F.Scale96ToScreen(3);
      F.FFormatCombo.BorderSpacing.Bottom := F.Scale96ToScreen(3);
      F.FFormatCombo.OnChange := @F.FormatChange;
    end;
    F.FBefore.Text := ASetup.Before;
    F.FBaseText := F.FBefore.Text;   // as the editor holds it (line ends and all)
    F.ShowBadges;
    F.FToInfoFor := -2;
    F.FCompare.Enabled := False;   // until the first conversion is done
    F.FSummary.Caption := 'Converting...';
    F.OnShow := @F.WindowShow;

    F.ShowModal;
    ASaved := F.FSaved;
    ASummary := F.FSummaryText;
  finally
    F.Free;
  end;
end;

initialization
  DotFormat := DefaultFormatSettings;
  DotFormat.DecimalSeparator := '.';
  DotFormat.ThousandSeparator := #0;

end.
