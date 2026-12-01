// Pagona - a database client for MySQL, PostgreSQL, Oracle and SQL Server
// Copyright (C) 2026 Randy Morrow
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License as published by the Free
// Software Foundation, either version 3 of the License, or (at your option)
// any later version. It is distributed WITHOUT ANY WARRANTY; see the file
// LICENSE for details.

unit pgnEditCmds;

{ Editing commands that work on any SQL editor: the query tabs and the
  Compatibility window's Original SQL share them. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SynEdit;

type
  TpgnCommentMode = (cmToggle, cmComment, cmUncomment);

{ Comments or uncomments, with "-- ", every line the selection touches
  (or the caret line). Comment always adds a level, Uncomment removes one,
  Toggle uncomments when every non-blank line is already commented.
  Blank lines inside a selection are left alone; a blank line on its own
  (or an empty editor) gets "-- " with the caret after it. Done as one edit, so a single Undo reverses
  it. "--" is a comment in every database Pagona talks to. }
procedure CommentEditorLines(AEditor: TSynEdit; AMode: TpgnCommentMode);

implementation

procedure CommentEditorLines(AEditor: TSynEdit; AMode: TpgnCommentMode);
var
  Y1, Y2, I, CaretX, CaretY, OldLen, IndentLen: Integer;
  NewLines: TStringList;
  AllCommented, AllBlank, Uncommenting, HadSelection: Boolean;
  S, T, Indent: string;
begin
  HadSelection := AEditor.SelAvail;
  CaretX := AEditor.LogicalCaretXY.X;
  CaretY := AEditor.LogicalCaretXY.Y;
  if AEditor.SelAvail then
  begin
    Y1 := AEditor.BlockBegin.Y;
    Y2 := AEditor.BlockEnd.Y;
    // a selection ending at column 1 doesn't include that line
    if (AEditor.BlockEnd.X = 1) and (Y2 > Y1) then
    begin
      Dec(Y2);
    end;
  end
  else
  begin
    Y1 := AEditor.CaretY;
    Y2 := Y1;
  end;
  if AEditor.Lines.Count = 0 then
  begin
    // empty editor: commenting starts a comment line
    if AMode <> cmUncomment then
    begin
      AEditor.InsertTextAtCaret('-- ');
    end;
    Exit;
  end;
  if (Y1 < 1) or (Y2 > AEditor.Lines.Count) then
  begin
    Exit;
  end;

  NewLines := TStringList.Create;
  try
    AllCommented := True;
    AllBlank := True;
    for I := Y1 to Y2 do
    begin
      S := AEditor.Lines[I - 1];
      NewLines.Add(S);
      T := TrimLeft(S);
      if T <> '' then
      begin
        AllBlank := False;
      end;
      if (T <> '') and (Copy(T, 1, 2) <> '--') then
      begin
        AllCommented := False;
      end;
    end;

    case AMode of
      cmComment:
        begin
          Uncommenting := False;
        end;
      cmUncomment:
        begin
          Uncommenting := True;
        end;
    else
      begin
        Uncommenting := AllCommented and not AllBlank;
      end;
    end;

    for I := 0 to NewLines.Count - 1 do
    begin
      S := NewLines[I];
      T := TrimLeft(S);
      if T = '' then
      begin
        // a blank line on its own gets a "-- " to type after; blank lines
        // inside a selection of code stay blank
        if AllBlank and not Uncommenting then
        begin
          NewLines[I] := S + '-- ';
        end;
        Continue;
      end;
      Indent := Copy(S, 1, Length(S) - Length(T));
      if Uncommenting then
      begin
        if Copy(T, 1, 3) = '-- ' then
        begin
          NewLines[I] := Indent + Copy(T, 4, MaxInt);
        end
        else if Copy(T, 1, 2) = '--' then
        begin
          NewLines[I] := Indent + Copy(T, 3, MaxInt);
        end;
      end
      else
      begin
        NewLines[I] := Indent + '-- ' + T;
      end;
    end;

    // replace the whole lines as one edit, so a single Undo reverses it
    AEditor.BlockBegin := Point(1, Y1);
    AEditor.BlockEnd := Point(Length(AEditor.Lines[Y2 - 1]) + 1, Y2);
    S := NewLines[0];
    for I := 1 to NewLines.Count - 1 do
    begin
      S := S + LineEnding + NewLines[I];
    end;
    OldLen := Length(AEditor.Lines[CaretY - 1]);
    IndentLen := Length(AEditor.Lines[CaretY - 1]) - Length(TrimLeft(AEditor.Lines[CaretY - 1]));
    AEditor.SelText := S;
    if HadSelection then
    begin
      // keep the lines selected, so the same key can undo the change
      AEditor.BlockBegin := Point(1, Y1);
      AEditor.BlockEnd := Point(Length(AEditor.Lines[Y2 - 1]) + 1, Y2);
    end
    else
    begin
      // no selection before, none after: the caret stays put, moved along
      // with the text, so a stray Enter can't wipe the line
      if AllBlank then
      begin
        // after the new "-- ", ready to type the comment
        CaretX := Length(AEditor.Lines[CaretY - 1]) + 1;
      end
      else if CaretX > IndentLen + 1 then
      begin
        CaretX := CaretX + Length(AEditor.Lines[CaretY - 1]) - OldLen;
      end;
      if CaretX < 1 then
      begin
        CaretX := 1;
      end;
      AEditor.BlockBegin := Point(CaretX, CaretY);
      AEditor.BlockEnd := Point(CaretX, CaretY);
      AEditor.LogicalCaretXY := Point(CaretX, CaretY);
    end;
  finally
    NewLines.Free;
  end;
end;

end.
