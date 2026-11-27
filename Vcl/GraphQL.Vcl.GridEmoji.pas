{*
 * GraphQL.Vcl.GridEmoji
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * VCL helper (not part of the runtime packages; the examples and the design-time query editor
 * compile it in): draws TDBGrid cells that
 * contain emoji with Direct2D/DirectWrite so they appear in colour. TDBGrid itself draws
 * text with GDI, which renders emoji as small monochrome glyphs.
 *
 * Usage: set DBGrid.DefaultDrawing := False and call from OnDrawColumnCell:
 *
 *   TGridEmojiPainter.DrawColumnCell(DBGrid1, Rect, DataCol, Column, State);
 *
 * Cells without emoji are drawn by the grid's own default drawing, so everything else
 * (columns, editing, selection, navigator) behaves as usual.
 *}

unit GraphQL.Vcl.GridEmoji;

interface

uses
  System.Types, System.Classes, System.UITypes, Vcl.Graphics, Vcl.Grids, Vcl.DBGrids;

type
  TGridEmojiPainter = class
  public
    // True when AText contains characters GDI cannot show in colour: surrogate pairs
    // (most emoji) or symbols from the Miscellaneous Symbols / Dingbats blocks.
    class function ContainsEmoji(const AText: string): Boolean; static;
    class procedure DrawColumnCell(AGrid: TDBGrid; const ARect: TRect;
      ADataCol: Integer; AColumn: TColumn; AState: TGridDrawState); static;
    // Draws AText inside ARect with colour emoji, using ACanvas's current font (and its colour
    // for the non-emoji text). Meant for custom cell painters that draw their own background -
    // for example a coloured cell - and would otherwise lose the colour glyphs to GDI.
    // Returns False (drawing nothing) when Direct2D is not available; draw the text yourself then.
    class function DrawTextWithEmoji(ACanvas: TCanvas; const ARect: TRect; const AText: string;
      AFormat: TTextFormat): Boolean; static;
  end;

implementation

uses
  Vcl.Direct2D;

class function TGridEmojiPainter.ContainsEmoji(const AText: string): Boolean;
var
  LChar: Char;
begin
  for LChar in AText do
    if ((LChar >= #$D800) and (LChar <= #$DFFF)) or      // surrogate pair (e.g. U+1F600)
       ((LChar >= #$2600) and (LChar <= #$27BF)) then    // symbols and dingbats (e.g. U+2705)
      Exit(True);
  Result := False;
end;

class function TGridEmojiPainter.DrawTextWithEmoji(ACanvas: TCanvas; const ARect: TRect;
  const AText: string; AFormat: TTextFormat): Boolean;
var
  LD2D:   TDirect2DCanvas;
  LLocal: TRect;
  LText:  string;
begin
  Result := TDirect2DCanvas.Supported;
  if not Result then Exit;
  LLocal := Rect(0, 0, ARect.Width, ARect.Height);
  LText  := AText;
  LD2D := TDirect2DCanvas.Create(ACanvas, ARect);
  try
    LD2D.BeginDraw;
    try
      LD2D.Font.Assign(ACanvas.Font);
      LD2D.Brush.Style := bsClear;
      LD2D.TextRect(LLocal, LText, AFormat);
    finally
      LD2D.EndDraw;
    end;
  finally
    LD2D.Free;
  end;
end;

class procedure TGridEmojiPainter.DrawColumnCell(AGrid: TDBGrid; const ARect: TRect;
  ADataCol: Integer; AColumn: TColumn; AState: TGridDrawState);
var
  LText: string;
  LD2D:  TDirect2DCanvas;
  LLocal: TRect;
begin
  if (AColumn.Field = nil) then
    LText := ''
  else
    LText := AColumn.Field.DisplayText;

  if (not ContainsEmoji(LText)) or (not TDirect2DCanvas.Supported) then
  begin
    AGrid.DefaultDrawColumnCell(ARect, ADataCol, AColumn, AState);
    Exit;
  end;

  // The grid has already put the right font and brush colours (normal / selected) on
  // its canvas; reuse them so the cell matches its neighbours.
  AGrid.Canvas.FillRect(ARect);

  LLocal := Rect(0, 0, ARect.Width, ARect.Height);
  LD2D := TDirect2DCanvas.Create(AGrid.Canvas, ARect);
  try
    LD2D.BeginDraw;
    try
      LD2D.Font.Assign(AGrid.Canvas.Font);
      LD2D.Brush.Style := bsClear;
      // Colour glyphs are on by default in Delphi's Direct2D canvas (Windows 10+).
      LD2D.TextRect(LLocal, 2, 2, LText);
    finally
      LD2D.EndDraw;
    end;
  finally
    LD2D.Free;
  end;
end;

end.
