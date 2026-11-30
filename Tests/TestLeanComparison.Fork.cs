using BTokenCore;

namespace BTokenCore_Testbench;

internal partial class Testbench
{
  partial class TestLeanComparison
  {
    class BlockchainForkComparison : BlockchainTestbench
    {
      const string NAME_TOKEN = "TestLeanComparisonFork";
      const byte TYPE_EVENT_BLOCK_BITCOIN = 1;
      const byte TYPE_EVENT_ROLLBACK_BITCOIN = 2;
      const byte TYPE_EVENT_BLOCK_BTOKEN = 3;
      const int SEED_FORKS = 4;
      const int COUNT_CASES_FORKS = 100;
      const int COUNT_EVENTS_MAX = 40;
      const int COUNT_BRANCHES_MAX = 4;
      const int COUNT_BLOCKS_BRANCH_MAX = 4;
      const int COUNT_ANCHORS_MAX = 3;
      const int COUNT_ROLLED_BACK_MAX = 3;
      const int COUNT_DELIVERED_MAX = 3;
      const int INDEX_SEGMENT_SWEPT_MAX = 15;
      const string PREFIX_LISTENER_FAILED = "Listener ";

      Random Random;
      Dictionary<byte[], Block> BlocksByHash;
      List<Header> HeadersBitcoin = [];
      List<Header> HeadersRequested = [];
      List<byte> Events = [];
      int CountEvents;


      BlockchainForkComparison(Random random, List<Block> blocks)
        : base(NAME_TOKEN, CreateLiteDatabase(), new BlockchainParentFake(CreateLiteDatabase()))
      {
        Random = random;
        BlocksByHash = blocks.ToDictionary(b => b.Header.Hash, new EqualityComparerByteArray());
      }

      internal static bool TestForkComparison(Wallet wallet, ref string message)
      {
        Console.WriteLine("  5. Fork Comparison: Compare fork choice with Lean on random anchor sequences.");

        CreateWalletFile(BlockchainBitcoin.NAME_TOKEN);
        CreateWalletFile(NAME_TOKEN);

        Random random = new(SEED_FORKS);
        TextWriter writerConsole = Console.Out;

        try
        {
          for (int i = 0; i < COUNT_CASES_FORKS; i++)
          {
            string nameCase = $"Fork comparison, seed {SEED_FORKS}, case {i}";
            StringWriter writerNode = new();
            Console.SetOut(writerNode);

            if (!TryCreateBlocks(wallet, random, out List<Block> blocks, ref message))
              return false;

            BlockchainForkComparison blockchain = new(random, blocks);
            blockchain.Load();

            if (!blockchain.TryRunEvents(nameCase, ref message)
              || !IsWithoutListenerFailed(nameCase, writerNode, ref message)
              || !blockchain.IsTipEqualToLean(nameCase, ref message))
              return false;
          }
        }
        finally
        {
          Console.SetOut(writerConsole);
        }

        return true;
      }

      static bool TryCreateBlocks(Wallet wallet, Random random, out List<Block> blocks, ref string message)
      {
        blocks = [];

        if (!TryCreateLedger(wallet, out Ledger ledger, ref message))
          return false;

        blocks.AddRange(ledger.GetBlocksInserted());

        for (int branch = 1, countBranches = random.Next(1, COUNT_BRANCHES_MAX + 1); branch <= countBranches; branch++)
        {
          int heightFork = random.Next(1, ledger.GetHeightTip() + 1);
          byte[] iDMiner = CreateIDAccount(random.Next(1, INDEX_SEGMENT_SWEPT_MAX + 1), (byte)(branch + 1));

          while (ledger.GetHeightTip() > heightFork)
            if (!ledger.TryRollBack($"Fork comparison, branch {branch} forking at height {heightFork}", out _, ref message))
              return false;

          for (int countBlocks = random.Next(1, COUNT_BLOCKS_BRANCH_MAX + 1); countBlocks > 0; countBlocks--)
          {
            bool isSpending = random.Next(2) == 0;
            List<TXBToken> tXs = [ledger.CreateCoinbase(wallet, iDMiner, isSpending ? FEE : 0)];

            if (isSpending)
              tXs.Add(ledger.CreateTXSpend(wallet, CreateIDAccount(random.Next(1, INDEX_SEGMENT_SWEPT_MAX + 1), (byte)random.Next(256)), VALUE_SPEND, t => { }));

            if (!ledger.TryInsertBlock($"Fork comparison, block of branch {branch}", tXs, isValidExpected: true, null, ref message))
              return false;

            blocks.Add(ledger.GetBlocksInserted()[^1]);
          }

          if (random.Next(4) == 0)
            blocks.Add(CreateBlockCoinbaseOffByOne(ledger, wallet, iDMiner));
        }

        return true;
      }

      static Block CreateBlockCoinbaseOffByOne(Ledger ledger, Wallet wallet, byte[] iDMiner)
      {
        Block block = CreateBlock([ledger.CreateCoinbase(wallet, iDMiner, 1)], ledger.GetHeightTip() + 1);
        BlockchainBToken.HeaderBToken header = (BlockchainBToken.HeaderBToken)block.Header;

        header.HashPrevious = ledger.GetBlocksInserted()[^1].Header.Hash;
        header.ComputeHash();
        block.Serialize();

        return block;
      }

      bool TryRunEvents(string nameCase, ref string message)
      {
        for (int countEvents = Random.Next(1, COUNT_EVENTS_MAX + 1); countEvents > 0; countEvents--)
        {
          int kindEvent = Random.Next(10);

          if (kindEvent < 5)
            MineBlockBitcoin();
          else if (kindEvent == 5)
            RollBackBlocksBitcoin();
          else if (!TryDeliverBlocksRequested(nameCase, ref message))
            return false;
        }

        return true;
      }

      void MineBlockBitcoin()
      {
        List<TXOutputTokenAnchor> anchors = [];

        for (int countAnchors = Random.Next(COUNT_ANCHORS_MAX + 1); countAnchors > 0; countAnchors--)
          anchors.Add(CreateAnchorRandom());

        List<TXOutputTokenAnchor> anchorsBlockStored = anchors.Where(a => BlocksStoredAwaitingAnchor.FindById(a.HashBlockReferenced) != null).ToList();

        Header headerBitcoin = ParentFake.MineBlockDrawn(anchors, Random);
        HeadersBitcoin.Add(headerBitcoin);

        AddEvent(TYPE_EVENT_BLOCK_BITCOIN, [
          .. headerBitcoin.Hash,
          .. VarInt.GetBytes(anchors.Count),
          .. anchors.SelectMany(a => a.IDToken.Concat(a.HashBlockReferenced).Concat(a.HashBlockPreviousReferenced))]);

        if (headerBitcoin.AnchorsWinner.TryGetValue(IDToken, out TXOutputTokenAnchor anchorWinner) && anchorsBlockStored.Contains(anchorWinner))
          AddEventBlockBToken(BlocksByHash[anchorWinner.HashBlockReferenced]);
      }

      TXOutputTokenAnchor CreateAnchorRandom()
      {
        List<Block> blocksAnchorable = BlocksByHash.Values.Where(b => !IsHeaderInTree(b.Header.Hash) && IsHeaderInTree(b.Header.HashPrevious)).ToList();
        List<Block> blocksCandidate = blocksAnchorable.Count > 0 && Random.Next(4) > 0 ? blocksAnchorable : [.. BlocksByHash.Values];
        Block block = blocksCandidate[Random.Next(blocksCandidate.Count)];

        return new TXOutputTokenAnchor
        {
          IDToken = Random.Next(10) == 0 ? ID_TOKEN : ID_TOKEN_BTOKEN,
          HashBlockReferenced = block.Header.Hash,
          HashBlockPreviousReferenced = block.Header.HashPrevious
        };
      }

      bool IsHeaderInTree(byte[] hash)
      {
        return ChainRoot.FindInTree(c => c.TryGetHeader(hash, out Header header) ? header : null) != null;
      }

      void RollBackBlocksBitcoin()
      {
        if (HeadersBitcoin.Count == 0)
          return;

        for (int countRolledBack = Random.Next(1, Math.Min(COUNT_ROLLED_BACK_MAX, HeadersBitcoin.Count) + 1); countRolledBack > 0; countRolledBack--)
        {
          AddEvent(TYPE_EVENT_ROLLBACK_BITCOIN, HeadersBitcoin[^1].Hash);
          HeadersBitcoin.RemoveAt(HeadersBitcoin.Count - 1);
        }

        ParentFake.RollBackTo(HeadersBitcoin.Count);
      }

      bool TryDeliverBlocksRequested(string nameCase, ref string message)
      {
        for (int countDelivered = Random.Next(1, COUNT_DELIVERED_MAX + 1); countDelivered > 0; countDelivered--)
        {
          while (FetchHeaderBlockMissingNext(h => true) is Header headerRequested)
            if (!HeadersRequested.Any(h => h.Hash.IsAllBytesEqual(headerRequested.Hash)))
              HeadersRequested.Add(headerRequested);

          if (HeadersRequested.Count == 0)
            return true;

          Header header = HeadersRequested[Random.Next(HeadersRequested.Count)];
          HeadersRequested.Remove(header);

          if (ChainRoot.FindInTree(c => c.HeadersAwaitingBlock.ContainsKey(header.Hash) ? c : null) == null)
            continue;

          Block block = BlocksByHash[header.Hash];
          AddEventBlockBToken(block);

          try
          {
            ReceiveBlock(block);
          }
          catch (ProtocolException)
          { }
          catch (Exception exception)
          {
            message = $"{nameCase}: C# threw {exception.GetType().Name} instead of a ProtocolException on receiving block {header.Hash.ToHexString()}: {exception.Message}";
            return false;
          }
        }

        return true;
      }

      void AddEventBlockBToken(Block block)
      {
        AddEvent(TYPE_EVENT_BLOCK_BTOKEN, [.. VarInt.GetBytes(block.LengthDataPayload), .. block.Buffer[..block.LengthDataPayload]]);
      }

      void AddEvent(byte typeEvent, byte[] data)
      {
        Events.Add(typeEvent);
        Events.AddRange(data);
        CountEvents += 1;
      }

      static bool IsWithoutListenerFailed(string nameCase, StringWriter writerNode, ref string message)
      {
        string lineListenerFailed = writerNode.ToString().Split('\n').FirstOrDefault(l => l.StartsWith(PREFIX_LISTENER_FAILED));

        if (lineListenerFailed == null)
          return true;

        message = $"{nameCase}: C# threw in a listener instead of rejecting: {lineListenerFailed}";
        return false;
      }

      bool IsTipEqualToLean(string nameCase, ref string message)
      {
        byte[] responseLean = LeanModel.Call(FUNCTION_FORK_CHOICE, [.. ChainRoot.HeaderRoot.Hash, .. IDToken, .. VarInt.GetBytes(CountEvents), .. Events]);
        Header headerTip = ChainRoot.HeaderTipBlockchain;

        return IsOutcomeEqual(
          $"{nameCase}, validated tip at height {headerTip.Height}",
          () => { },
          responseLean,
          () => [.. headerTip.Hash, .. BitConverter.GetBytes(headerTip.Height), .. SerializeAccounts(LiteDatabase)],
          out _,
          ref message);
      }
    }
  }
}
