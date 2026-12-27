unit DBXClientDataSetReg;

interface

procedure Register;

implementation

{$R DBXClientDataSetReg.dcr}

uses
  Classes, DBXClientDataSet;

procedure Register;
begin
  RegisterComponents('dbExpress', [TDBXClientDataSet]);
end;

end.
