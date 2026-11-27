program MondayDemo;

uses
  Vcl.Forms,
  MondayDemoMain in 'MondayDemoMain.pas' {MondayDemoForm},
  GraphQL.Vcl.GridEmoji in '..\..\Vcl\GraphQL.Vcl.GridEmoji.pas',
  GridStatusPainter in 'GridStatusPainter.pas',
  MondayRawQueryDemo in 'MondayRawQueryDemo.pas' {MondayRawQueryDemoForm};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TMondayDemoForm, MondayDemoForm);
  Application.Run;
end.
