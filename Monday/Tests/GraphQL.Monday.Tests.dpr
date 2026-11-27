program GraphQL.Monday.Tests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  GraphQL.Monday.Mocks              in 'GraphQL.Monday.Mocks.pas',
  GraphQL.Monday.Connection.Tests   in 'GraphQL.Monday.Connection.Tests.pas',
  GraphQL.Monday.Schema.Tests       in 'GraphQL.Monday.Schema.Tests.pas',
  GraphQL.Monday.DataSet.Tests      in 'GraphQL.Monday.DataSet.Tests.pas';

var
  Runner:  ITestRunner;
  Results: IRunResults;
begin
  try
    Runner := TDUnitX.CreateRunner;
    Runner.AddLogger(TDUnitXConsoleLogger.Create(True));
    Runner.FailsOnNoAsserts := True;
    Results := Runner.Execute;
    if not Results.AllPassed then
      System.ExitCode := EXIT_ERRORS;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      System.ExitCode := EXIT_ERRORS;
    end;
  end;
end.
