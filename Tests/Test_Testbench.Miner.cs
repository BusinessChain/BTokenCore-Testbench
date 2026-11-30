using System.Security.Cryptography;

using BTokenCore;

namespace BTokenCore_Testbench;

internal partial class Testbench
{
  abstract partial class Test_Testbench
  {
    protected class MinerTestbench
    {
      internal const long BUDGET_IDLE = 1;
      const string IP_PEER_BITCOIN = "10.0.5.1";
      const int SECONDS_TIMEOUT_CONNECT = 10;

      BlockchainTestbench Blockchain;
      BlockchainParentFake ParentFake;
      internal CommunicationFake Communication = new();
      internal NetworkBToken NetworkBToken;
      internal NetworkBitcoin NetworkBitcoin;
      internal BlockchainParentFake.AnchorerParentFake Anchorer;
      internal BlockchainBToken.Miner Miner;


      internal MinerTestbench(BlockchainTestbench blockchain)
      {
        Blockchain = blockchain;
        ParentFake = blockchain.ParentFake;

        NetworkBToken = new(blockchain, Communication, port: 8777, seedAddresses: []);
        NetworkBitcoin = new(ParentFake, Communication);
        Anchorer = new(ParentFake, NetworkBitcoin);
        Miner = new(blockchain, NetworkBToken, ParentFake, NetworkBitcoin, Anchorer);
      }

      internal BlockchainBitcoin.TXBitcoin Fund(long value)
      {
        BlockchainBitcoin.TXBitcoin tXFunding = new();

        tXFunding.Inputs.Add(new BlockchainBitcoin.TXInputBitcoin
        {
          TXIDOutput = RandomNumberGenerator.GetBytes(32),
          IndexOutput = 0
        });

        tXFunding.TXOutputs.Add(new TXOutputP2PKH(value, Anchorer.Wallet.Hash160KeyPublicReceiving));
        tXFunding.Serialize(Anchorer.Wallet, Anchorer.Wallet.GetHash160sKey());

        ParentFake.MineBlock([tXFunding]);

        return tXFunding;
      }

      internal bool TryMineAnchor(string nameCase, Action mine, out BlockchainBitcoin.TXBitcoin tXAnchor, ref string message)
      {
        tXAnchor = null;

        if (!IsAccepted($"{nameCase}, mining", mine, ref message))
          return false;

        List<BlockchainBitcoin.TXBitcoin> anchors = Anchorer.GetAnchorsUnconfirmed();

        if (anchors.Count == 1)
        {
          tXAnchor = anchors[0];
          return true;
        }

        message = $"{nameCase}: mining left {anchors.Count} anchors at the Bitcoin tip, expected one.";
        return false;
      }

      internal void ReplaceAnchorsMissed()
      {
        int countAnchorsMissed = Anchorer.CountAnchorsMissed(DateTime.MaxValue);

        if (countAnchorsMissed > 0)
          Miner.MineBlock(countAnchorsMissed);
      }

      internal void SetFeeAnchor()
      {
        Blockchain.RunLocked(() =>
        {
          Miner.StartMining(BUDGET_IDLE);
          Miner.StopMining();
        }).Wait();
      }

      internal bool TryConnectPeerBitcoin(string nameCase, ref string message)
      {
        NetworkBitcoin.ConfigurationNetwork.SeedAddresses = [];
        NetworkBitcoin.ConfigurationNetwork.CountMaxInboundConnections = 1;
        NetworkBitcoin.Start();

        if (!TryHandshakeInbound(nameCase, Communication.ConnectInbound(IP_PEER_BITCOIN), ref message))
          return false;

        if (SpinWait.SpinUntil(NetworkBitcoin.IsPeerConnected, TimeSpan.FromSeconds(SECONDS_TIMEOUT_CONNECT)))
          return true;

        message = $"{nameCase}: the fake Bitcoin peer did not connect within {SECONDS_TIMEOUT_CONNECT} seconds.";
        return false;
      }
    }
  }
}
