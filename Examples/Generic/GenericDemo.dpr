program GenericDemo;

uses
  Vcl.Forms,
  GenericDemoMain in 'GenericDemoMain.pas' {GenericDemoForm},
  GraphQL.Vcl.GridEmoji in '..\..\Vcl\GraphQL.Vcl.GridEmoji.pas',
  GraphQL.Vcl.SchemaExplorer in '..\..\Vcl\GraphQL.Vcl.SchemaExplorer.pas' {SchemaExplorerFrame: TFrame};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TGenericDemoForm, GenericDemoForm);
  Application.Run;
end.