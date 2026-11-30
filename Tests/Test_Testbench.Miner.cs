using System.Security.Cryptography;

using BTokenCore;

namespace BTokenCore_Testbench;

internal partial class Testbench
{
  abstract partial class Test_Testbench
  {
    protected class MinerTestbench
    {
      BlockchainParentFake ParentFake;
      internal CommunicationFake Communication = new();
      internal NetworkBToken NetworkBToken;
      internal NetworkBitcoin NetworkBitcoin;
      internal BlockchainParentFake.AnchorerParentFake Anchorer;
      internal BlockchainBToken.Miner Miner;


      internal MinerTestbench(BlockchainTestbench blockchain)
      {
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
    }
  }
}
