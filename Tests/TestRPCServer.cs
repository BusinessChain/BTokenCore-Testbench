using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

using BTokenCore;


namespace BTokenCore_Testbench;

internal partial class Testbench
{
  class TestRPCServer : Test_Testbench
  {
    const string NAME_TOKEN_BTOKEN = "TokenBToken";
    const string TX_RAW_INVALID = "00";
    const string SIGNATURE_INVALID = "00";

    HttpClient HttpClient = new();
    string URLRPC;


    internal TestRPCServer(Testbench testbench)
      : base(testbench)
    { }

    internal override bool TryRun(out string message)
    {
      message = "";

      string directoryPrevious = Directory.GetCurrentDirectory();
      string directoryNode = Path.Combine(Path.GetTempPath(), Path.GetRandomFileName());

      Directory.CreateDirectory(directoryNode);

      try
      {
        Directory.SetCurrentDirectory(directoryNode);

        CreateWalletFile(BlockchainBitcoin.NAME_TOKEN);
        CreateWalletFile(NAME_TOKEN_BTOKEN);

        int portRPC = GetPortFree();

        Node node = new(new CommunicationFake());
        node.Start(portRPC);

        URLRPC = $"http://127.0.0.1:{portRPC}/";

        return Test_Methods(ref message)
          && Test_SubmitTXBTokenSigned(new Node.RPCServer(node, portRPC), ref message)
          && Test_Errors(ref message);
      }
      finally
      {
        Directory.SetCurrentDirectory(directoryPrevious);
      }
    }

    static int GetPortFree()
    {
      TcpListener tcpListener = new(IPAddress.Loopback, 0);
      tcpListener.Start();

      int port = ((IPEndPoint)tcpListener.LocalEndpoint).Port;

      tcpListener.Stop();

      return port;
    }

    bool Test_Methods(ref string message)
    {
      Console.WriteLine("  1. RPC Methods: startMining and stopMining return results with their ids.");

      return IsResult("startMining", 1, Call("""{"jsonrpc":"2.0","id":1,"method":"startMining","params":{"budget":1000}}"""), ref message)
        && IsResult("stopMining", 2, Call("""{"jsonrpc":"2.0","id":2,"method":"stopMining"}"""), ref message);
    }

    bool Test_SubmitTXBTokenSigned(Node.RPCServer rPCServer, ref string message)
    {
      Console.WriteLine("  2. RPC Submit: submitTXBTokenSigned returns Node's error for an invalid TX.");

      string messageNode;

      try
      {
        rPCServer.SubmitTXBTokenSigned(Convert.FromHexString(TX_RAW_INVALID), Convert.FromHexString(SIGNATURE_INVALID)).GetAwaiter().GetResult();
        message = "submitTXBTokenSigned: Node accepted the invalid TX.";
        return false;
      }
      catch (Exception exception)
      {
        messageNode = exception.Message;
      }

      return IsError("submitTXBTokenSigned", messageNode, Call($$$"""{"jsonrpc":"2.0","id":3,"method":"submitTXBTokenSigned","params":{"tXUnsigned":"{{{TX_RAW_INVALID}}}","signature":"{{{SIGNATURE_INVALID}}}"}}"""), ref message);
    }

    bool Test_Errors(ref string message)
    {
      Console.WriteLine("  3. RPC Errors: Faulty requests return errors, RPCServer keeps answering.");

      return IsError("unknown method", "Method getNothing not found.", Call("""{"jsonrpc":"2.0","id":4,"method":"getNothing"}"""), ref message)
        && IsError("startMining without parameters", null, Call("""{"jsonrpc":"2.0","id":5,"method":"startMining"}"""), ref message)
        && IsError("body without JSON", null, Call("no json"), ref message)
        && IsResult("stopMining after errors", 6, Call("""{"jsonrpc":"2.0","id":6,"method":"stopMining"}"""), ref message);
    }

    JsonElement Call(string body)
    {
      using HttpResponseMessage response = HttpClient.PostAsync(URLRPC, new StringContent(body, Encoding.UTF8)).GetAwaiter().GetResult();

      using JsonDocument document = JsonDocument.Parse(response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult());

      return document.RootElement.Clone();
    }

    static bool IsResult(string nameCase, int id, JsonElement response, ref string message)
    {
      if (response.TryGetProperty("error", out JsonElement error))
        message = $"{nameCase}: RPCServer returned the error {error}.";
      else if (!response.TryGetProperty("result", out _))
        message = $"{nameCase}: the response {response} carries no result.";
      else if (response.GetProperty("id").ValueKind != JsonValueKind.Number || response.GetProperty("id").GetInt32() != id)
        message = $"{nameCase}: the response {response} does not carry the id {id}.";
      else
        return true;

      return false;
    }

    static bool IsError(string nameCase, string messageExpected, JsonElement response, ref string message)
    {
      if (!response.TryGetProperty("error", out JsonElement error))
        message = $"{nameCase}: the response {response} carries no error.";
      else if (messageExpected != null && error.GetProperty("message").GetString() != messageExpected)
        message = $"{nameCase}: the error message is \"{error.GetProperty("message").GetString()}\" instead of \"{messageExpected}\".";
      else
        return true;

      return false;
    }
  }
}