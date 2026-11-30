using BTokenCore;

using LiteDB;

namespace BTokenCore_Testbench;

internal partial class Testbench
{
  abstract partial class Test_Testbench
  {
    protected class BlockchainParentFake : BlockchainBitcoin
    {
      class ParserParentFake : BlockchainBitcoin.ParserBitcoin
      {
        internal override Header ParseHeader(byte[] buffer, ref int index)
        {
          return new BlockchainBToken.HeaderBToken(buffer, ref index);
        }
      }

      internal class AnchorerParentFake : AnchorerBitcoin
      {
        internal bool IsAnchorFailingOnce;

        internal AnchorerParentFake(BlockchainParentFake blockchain, NetworkBitcoin network)
          : this(blockchain, network, blockchain.LiteDatabase)
        { }

        internal AnchorerParentFake(BlockchainBitcoin blockchain, NetworkBitcoin network, LiteDatabase liteDatabase)
          : base(blockchain, network, liteDatabase)
        { }

        internal override bool TryCreateTXAnchor(TXOutputTokenAnchor tokenAnchor, long feeAnchor, long budget)
        {
          if (IsAnchorFailingOnce)
          {
            IsAnchorFailingOnce = false;
            throw new InvalidOperationException("The anchor fails once as set by IsAnchorFailingOnce.");
          }

          return base.TryCreateTXAnchor(tokenAnchor, feeAnchor, budget);
        }

        internal override long GetFeeAnchorMin()
        {
          return BlockchainTestbench.FEE_ANCHOR;
        }

        internal List<TXBitcoin> GetAnchorsUnconfirmed()
        {
          return LoadAnchorsUnconfirmed().Cast<TXBitcoin>().ToList();
        }
      }

      internal BlockchainParentFake(LiteDatabase liteDatabase)
        : base(liteDatabase, new SemaphoreSlim(1))
      {
        Parser = new ParserParentFake();
      }

      protected override Header CreateHeaderRoot()
      {
        return new BlockchainBToken.HeaderBToken { Hash = new byte[32], Height = 0 };
      }

      internal Header MineBlock(List<TXBitcoin> tXs, params TXOutputTokenAnchor[] anchors)
      {
        return InsertBlockMined(AppendBlockMined(tXs, anchors, anchors, Random.Shared));
      }

      internal Header MineBlockDrawn(List<TXOutputTokenAnchor> anchors, Random random)
      {
        return InsertBlockMined(AppendBlockMined([], [.. anchors], [], random));
      }

      Header InsertBlockMined(Block block)
      {
        ChainRoot.BlocksQueued.Add(block.Header.Height, block);

        UpdateTipBlockchain(ChainRoot);

        return block.Header;
      }

      internal void CatchUpAnchors(List<Block> blocksLedger)
      {
        List<Block> blocks = blocksLedger
          .Select(b => CreateAnchor(b.Header.Hash, b.Header.HashPrevious))
          .Select(a => AppendBlockMined([], [a], [a], Random.Shared))
          .ToList();

        AppendBlockMined([], [], [], Random.Shared);

        foreach (Block block in blocks)
          ChainRoot.BlocksQueued.Add(block.Header.Height, block);

        UpdateTipBlockchain(ChainRoot);
      }

      Block AppendBlockMined(List<TXBitcoin> tXs, TXOutputTokenAnchor[] anchors, TXOutputTokenAnchor[] anchorsWinner, Random random)
      {
        int height = ChainRoot.HeaderTip.Height + 1;
        Block block = new(0);
        block.TXs.AddRange(tXs);

        if (anchors.Length > 0)
        {
          TXBitcoin tXAnchors = new() { LockTime = height - 1 };
          tXAnchors.TXOutputs.AddRange(anchors);
          block.TXs.Add(tXAnchors);
        }

        List<TXOutputTokenAnchor> anchorsEligible = ParserToken.EnumerateAnchorsEligible(block.TXs, height).ToList();
        BlockchainBToken.HeaderBToken header;

        do
        {
          byte[] merkleRoot = new byte[32];
          random.NextBytes(merkleRoot);

          header = new(
            headerHash: null,
            hashPrevious: ChainRoot.HeaderTip.Hash,
            merkleRootHash: merkleRoot,
            hashAccounts: new byte[32],
            nonce: 0);

          header.ComputeHash();
          ParserToken.DrawAnchorsWinner(header, anchorsEligible, 0);
        }
        while (anchorsWinner.Any(a => header.AnchorsWinner[a.IDToken] != a));

        ChainRoot.AppendHeader(header);
        block.Header = header;

        return block;
      }

      internal void MineAnchors(List<Block> blocksLedger)
      {
        foreach (Block blockLedger in blocksLedger)
          MineBlock([], CreateAnchor(blockLedger.Header.Hash, blockLedger.Header.HashPrevious));
      }

      internal static TXOutputTokenAnchor CreateAnchor(byte[] hashBlock, byte[] hashBlockPrevious)
      {
        return new TXOutputTokenAnchor
        {
          IDToken = ID_TOKEN_BTOKEN,
          HashBlockReferenced = hashBlock,
          HashBlockPreviousReferenced = hashBlockPrevious
        };
      }

      internal BlockchainParentFake Restart()
      {
        return new BlockchainParentFake(LiteDatabase);
      }

      internal void DeleteBlocksStored(int heightFirst, int heightLast)
      {
        BlocksCompact.DeleteMany(Query.Between(NAME_FIELD_ID, heightFirst, heightLast));
      }

      internal void RollBackTo(int height)
      {
        Header headerCutOff = ChainRoot.HeaderTipBlockchain.GetHeaderAncestor(height + 1);

        RollBack(height);
        ChainRoot.CutOff(headerCutOff);

        UpdateTipBlockchain(ChainRoot);
      }
    }
  }
}
