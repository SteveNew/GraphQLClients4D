{*
 * GridStatusPainter
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * Example helper (VCL only, not part of the library packages): draws the cells of monday.com
 * status columns - "Status", "Priority" and any other column of type status - with the whole cell
 * in the colour monday.com gives each label, like monday.com's own board view. The colours come from the library
 * (TMondayDataSet.TryGetStatusColor, plain RGB values); this unit only paints them.
 *
 * Usage: set DBGrid.DefaultDrawing := False and call from OnDrawColumnCell; it returns False
 * for every other cell, which you then draw as usual:
 *
 *   if not TGridStatusPainter.TryDrawColumnCell(DBGrid1, MondayDataSet1, Rect, Column, State) then
 *     DBGrid1.DefaultDrawColumnCell(Rect, DataCol, Column, State);
 *}

unit GridStatusPainter;

interface

uses
  System.Types, Vcl.Grids, Vcl.DBGrids,
  GraphQL.Monday.DataSet;

type
  TGridStatusPainter = class
  public
    // Fills the cell with the label's colour, draws the label centred and returns True, or returns
    // False (drawing nothing) when the cell is not a status label that monday.com has a colour for.
    class function TryDrawColumnCell(AGrid: TDBGrid; ADataSet: TMondayDataSet;
      const ARect: TRect; AColumn: TColumn; AState: TGridDrawState): Boolean; static;
  end;

implementation

uses
  Winapi.Windows, System.UITypes, Vcl.Graphics,
  GraphQL.Monday.Schema,
  GraphQL.Vcl.GridEmoji;   // ..\..\Vcl - for labels that contain emoji

// $00RRGGBB (the library's neutral order) to a VCL TColor
function ToColor(ARGB: Cardinal): TColor;
begin
  Result := TColor(RGB((ARGB shr 16) and $FF, (ARGB shr 8) and $FF, ARGB and $FF));
end;

class function TGridStatusPainter.TryDrawColumnCell(AGrid: TDBGrid; ADataSet: TMondayDataSet;
  const ARect: TRect; AColumn: TColumn; AState: TGridDrawState): Boolean;
var
  LText:     string;
  LColor:    TMondayLabelColor;
  LTextRect: TRect;
  LLuma:     Integer;
begin
  Result := False;
  if (ADataSet = nil) or (AColumn.Field = nil) then Exit;
  LText := AColumn.Field.DisplayText;
  if not ADataSet.TryGetStatusColor(AColumn.FieldName, LText, LColor) then Exit;

  // The whole cell takes the label's colour, as on monday.com's site
  AGrid.Canvas.Brush.Style := bsSolid;
  AGrid.Canvas.Brush.Color := ToColor(LColor.Fill);
  AGrid.Canvas.FillRect(ARect);

  LTextRect := ARect;
  InflateRect(LTextRect, -4, 0);   // keep the text off the cell edges

  // White text like monday.com, dark text on light fills
  LLuma := (((LColor.Fill shr 16) and $FF) * 299 + ((LColor.Fill shr 8) and $FF) * 587 +
            (LColor.Fill and $FF) * 114) div 1000;
  if LLuma > 190 then
    AGrid.Canvas.Font.Color := clBlack
  else
    AGrid.Canvas.Font.Color := clWhite;
  AGrid.Canvas.Brush.Style := bsClear;
  // GDI draws emoji as monochrome glyphs, so a label such as "Critical <warning sign>" goes through
  // the Direct2D helper (colour emoji); everything else uses plain GDI text.
  if not (TGridEmojiPainter.ContainsEmoji(LText) and
          TGridEmojiPainter.DrawTextWithEmoji(AGrid.Canvas, LTextRect, LText,
            [tfCenter, tfVerticalCenter, tfSingleLine, tfEndEllipsis])) then
    AGrid.Canvas.TextRect(LTextRect, LText, [tfCenter, tfVerticalCenter, tfSingleLine, tfEndEllipsis]);
  AGrid.Canvas.Brush.Style := bsSolid;

  if gdFocused in AState then
    AGrid.Canvas.DrawFocusRect(ARect);
  Result := True;
end;

end.