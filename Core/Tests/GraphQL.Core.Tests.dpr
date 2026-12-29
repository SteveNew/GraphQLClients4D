program GraphQL.Core.Tests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  GraphQL.Core.Mocks               in 'GraphQL.Core.Mocks.pas',
  GraphQL.Core.Transport.Tests     in 'GraphQL.Core.Transport.Tests.pas',
  GraphQL.Core.Connection.Tests    in 'GraphQL.Core.Connection.Tests.pas',
  GraphQL.Core.TypeMapper.Tests    in 'GraphQL.Core.TypeMapper.Tests.pas',
  GraphQL.Core.DataSet.Tests       in 'GraphQL.Core.DataSet.Tests.pas',
  GraphQL.Core.ApplyUpdates.Tests  in 'GraphQL.Core.ApplyUpdates.Tests.pas',
  GraphQL.Core.Query.Tests      in 'GraphQL.Core.Query.Tests.pas',
  GraphQL.Core.Introspection.Tests in 'GraphQL.Core.Introspection.Tests.pas',
  GraphQL.Core.Async.Tests         in 'GraphQL.Core.Async.Tests.pas';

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
