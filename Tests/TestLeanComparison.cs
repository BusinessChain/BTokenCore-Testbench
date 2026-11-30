using KeyAccount = (string keyPrivate, byte[] keyPublic, byte[] iD);

using System.Numerics;
using System.Security.Cryptography;
using System.Text;

using BTokenCore;

using LiteDB;

namespace BTokenCore_Testbench;

internal partial class Testbench
{
  partial class TestLeanComparison : Test_Testbench
  {
    const uint FUNCTION_VERIFY_BLOCK = 1;
    const uint FUNCTION_INSERT_BLOCK = 2;
    const uint FUNCTION_INSTALL = 3;
    const uint FUNCTION_FORK_CHOICE = 4;
    const uint FUNCTION_ECHO = 7;
    const uint FUNCTION_SHA256 = 8;
    const string NAME_COLLECTION_ACCOUNTS = "accounts";
    const int SEED_BRIDGE = 5;
    const int EXPONENT_SIZE_MAX = 23;
    const int COUNT_SIZES_RANDOM = 100;
    const int SIZE_RANDOM_MAX = 1 << 16;


    internal TestLeanComparison(Testbench testbench)
      : base(testbench)
    { }

    internal override bool TryRun(out string message)
    {
      message = "";

      return TestBridgeComparison(ref message)
        && BlockchainComparison.TestBlockComparison(ref message)
        && BlockchainComparison.TestInsertionComparison(ref message)
        && BlockchainComparison.TestInstallComparison(ref message)
        && BlockchainForkComparison.TestForkComparison(Testbench.Wallet, ref message);
    }

    static bool TestBridgeComparison(ref string message)
    {
      Console.WriteLine("  1. Bridge Comparison: Send requests of random sizes through Lean's echo and SHA256 functions.");

      Random random = new(SEED_BRIDGE);
      List<int> sizes = [0];

      for (int exponent = 1; exponent <= EXPONENT_SIZE_MAX; exponent++)
        sizes.AddRange([(1 << exponent) - 1, 1 << exponent, (1 << exponent) + 1]);

      for (int i = 0; i < COUNT_SIZES_RANDOM; i++)
        sizes.Add(random.Next(SIZE_RANDOM_MAX));

      foreach (int size in sizes)
      {
        byte[] request = new byte[size];
        random.NextBytes(request);

        if (!IsResponseBridgeEqual(FUNCTION_ECHO, request, request, ref message)
          || !IsResponseBridgeEqual(FUNCTION_SHA256, request, SHA256.HashData(request), ref message))
          return false;
      }

      return true;
    }

    static bool IsResponseBridgeEqual(uint function, byte[] request, byte[] payloadExpected, ref string message)
    {
      byte[] response = LeanModel.Call(function, request);

      if (response.Length > 0 && response[0] == 0 && response.AsSpan(1).SequenceEqual(payloadExpected))
        return true;

      message = $"Bridge comparison, seed {SEED_BRIDGE}, function {function}, request of {request.Length} bytes: Lean answered {response.Length} bytes instead of status byte 0 followed by the expected {payloadExpected.Length} bytes.";
      return false;
    }

    static byte[] SerializeAccounts(LiteDatabase liteDatabase)
    {
      List<byte> bytes = [];
      int countAccounts = 0;

      foreach (BlockchainBToken.Account account in liteDatabase.GetCollection<BlockchainBToken.Account>(NAME_COLLECTION_ACCOUNTS).Query().OrderBy(Blockchain.NAME_FIELD_ID).ToEnumerable())
      {
        bytes.AddRange(account.ID);
        bytes.AddRange(BitConverter.GetBytes(account.HeightAccountCreated));
        bytes.AddRange(BitConverter.GetBytes(account.Nonce));
        bytes.AddRange(BitConverter.GetBytes(account.Balance));

        countAccounts += 1;
      }

      return [.. VarInt.GetBytes(countAccounts), .. bytes];
    }

    static bool IsOutcomeEqual(string nameCase, Action runCSharp, byte[] responseLean, Func<byte[]> serializeResultCSharp, out bool isAccepted, ref string message)
    {
      string rejectionCSharp = null;

      try
      {
        runCSharp();
      }
      catch (ProtocolException exception)
      {
        rejectionCSharp = exception.Message;
      }
      catch (Exception exception)
      {
        isAccepted = false;
        message = $"{nameCase}: C# threw {exception.GetType().Name} instead of a ProtocolException: {exception.Message}";
        return false;
      }

      isAccepted = rejectionCSharp == null;

      if (isAccepted != (responseLean[0] == 0))
      {
        message = isAccepted
          ? $"{nameCase}: C# accepted, Lean rejected: {Encoding.UTF8.GetString(responseLean, 1, responseLean.Length - 1)}"
          : $"{nameCase}: C# rejected: {rejectionCSharp}, Lean accepted.";
        return false;
      }

      if (!isAccepted || responseLean.AsSpan(1).SequenceEqual(serializeResultCSharp()))
        return true;

      message = $"{nameCase}: C# and Lean accepted with different results.";
      return false;
    }

    abstract class BlockchainComparison : BlockchainTestbench
    {
      const int SEED_BLOCKS = 1;
      const int SEED_INSERTION = 2;
      const int SEED_INSTALL = 3;
      const int COUNT_CASES_BLOCKS = 300;
      const int COUNT_SPENDS_MAX = 3;
      const int COUNT_KEYS = 6;
      const int COUNT_HEIGHTS_RECIPIENT = 64;
      const int HEIGHT_TIP_SERVING = COUNT_SEGMENTS + 52;

      enum MutationBlock
      {
        None,
        AccountsAtLimit,
        CoinbaseOffByOne,
        NonceWrong,
        HeightAccountCreatedWrong,
        SpendAboveBalance,
        TXReplayed,
        LockTimeAnchorWrong,
        HashAccountsWrong,
        ByteFlipped,
        AccountsBeyondLimit
      }

      enum MutationInstall
      {
        None,
        SegmentMismatching,
        SegmentInvalid,
        SegmentForged,
        CarriedSpendMissing
      }

      internal static bool TestBlockComparison(ref string message)
      {
        Console.WriteLine("  2. Block Comparison: Compare ParseBlock with Lean VerifyBlock on random blocks.");

        return new LedgerRandom(SEED_BLOCKS).TryCompareBlocks("Block comparison", isInsertionCompared: false, ref message);
      }

      internal static bool TestInsertionComparison(ref string message)
      {
        Console.WriteLine("  3. Insertion Comparison: Compare InsertBlock with Lean InsertBlock on random block sequences.");

        return new LedgerRandom(SEED_INSERTION).TryCompareBlocks("Insertion comparison", isInsertionCompared: true, ref message);
      }

      internal static bool TestInstallComparison(ref string message)
      {
        Console.WriteLine("  4. Install Comparison: Compare Install with Lean Install on served and mutated sweeps.");

        LedgerRandom ledgerServing = new(SEED_INSTALL);

        if (!ledgerServing.TryGrow(HEIGHT_TIP_SERVING, ref message))
          return false;

        MutationInstall[] mutations = Enum.GetValues<MutationInstall>();

        for (int i = 0; i < mutations.Length; i++)
          if (!ledgerServing.TryCompareInstall(i, mutations[i], ref message))
            return false;

        return true;
      }

      static Block ParseBlockBytes(byte[] bytesBlock, int height)
      {
        return ParseBlockBuffer(bytesBlock, new BlockchainBToken.HeaderBToken
        {
          Hash = Crypto.ComputeHash256(bytesBlock.AsSpan(0, BlockchainBToken.HeaderBToken.COUNT_HEADER_BYTES)),
          HashPrevious = bytesBlock[4..36],
          Height = height
        });
      }

      static byte[] SerializeBlock(Block block, byte[] hashPrevious, byte[] hashAccounts)
      {
        BlockchainBToken.HeaderBToken header = (BlockchainBToken.HeaderBToken)block.Header;
        header.HashPrevious = hashPrevious;
        header.HashAccounts = hashAccounts;
        header.ComputeHash();

        block.Serialize();

        return block.Buffer[..block.LengthDataPayload];
      }

      static void Sign(TXBToken tX, string keyPrivate)
      {
        tX.SerializeUnsigned();

        byte[] signature = Crypto.GetSignature(keyPrivate, [.. ID_TOKEN_BTOKEN, .. tX.TXRaw]);
        tX.TXRaw = [.. tX.TXRaw, (byte)signature.Length, .. signature];
      }

      class LedgerRandom
      {
        int Seed;
        Random Random;
        LiteDatabase LiteDatabase = CreateLiteDatabase();
        DatabaseAccounts Accounts = new();
        List<KeyAccount> Keys = [];
        List<byte[]> IDsRecipient = [];
        List<TXBToken> TXsSpent = [];
        List<(Block block, byte[] bytesBlock)> BlocksInserted = [];


        internal LedgerRandom(int seed)
        {
          Seed = seed;
          Random = new Random(seed);

          Accounts.Load(LiteDatabase);
          Accounts.Install([], new BlockchainBToken.HeaderBToken { Hash = new byte[32], Height = 0 }, null, out _);

          for (int i = 0; i < COUNT_KEYS; i++)
            Keys.Add(CreateKey());
        }

        internal bool TryCompareBlocks(string nameComparison, bool isInsertionCompared, ref string message)
        {
          byte[] accountsLean = [.. VarInt.GetBytes(0)];

          for (int i = 0; i < COUNT_CASES_BLOCKS; i++)
          {
            MutationBlock mutationDrawn = Random.Next(2) == 0 ? MutationBlock.None : (MutationBlock)Random.Next(1, Enum.GetValues<MutationBlock>().Length);
            (byte[] bytesBlock, MutationBlock mutation) = CreateBlockRandom(mutationDrawn, COUNT_SPENDS_MAX);

            int height = BlocksInserted.Count + 1;
            byte[] requestBlock = [.. BitConverter.GetBytes(height), .. bytesBlock];
            Block block = null;

            byte[] response = isInsertionCompared
              ? LeanModel.Call(FUNCTION_INSERT_BLOCK, [.. accountsLean, .. requestBlock])
              : LeanModel.Call(FUNCTION_VERIFY_BLOCK, requestBlock);

            if (!IsOutcomeEqual(
              $"{nameComparison}, seed {Seed}, case {i} with mutation {mutation} at height {height}",
              () =>
              {
                block = ParseBlockBytes(bytesBlock, height);

                if (isInsertionCompared)
                  LiteDatabase.RunTransaction(() => Accounts.InsertBlock(block));
              },
              response,
              () => isInsertionCompared ? SerializeAccounts(LiteDatabase) : [],
              out bool isAccepted,
              ref message))
              return false;

            if (!isAccepted)
              continue;

            if (isInsertionCompared)
              accountsLean = response[1..];
            else
            {
              try
              {
                LiteDatabase.RunTransaction(() => Accounts.InsertBlock(block));
              }
              catch (ProtocolException)
              {
                continue;
              }
            }

            Append(block, bytesBlock);
          }

          return true;
        }

        internal bool TryGrow(int heightTip, ref string message)
        {
          while (BlocksInserted.Count < heightTip)
          {
            (byte[] bytesBlock, _) = CreateBlockRandom(MutationBlock.None, countSpendsMax: 1);
            int height = BlocksInserted.Count + 1;

            try
            {
              Block block = ParseBlockBytes(bytesBlock, height);
              LiteDatabase.RunTransaction(() => Accounts.InsertBlock(block));
              Append(block, bytesBlock);
            }
            catch (ProtocolException exception)
            {
              message = $"Install comparison, seed {Seed}: C# rejected the generated valid block at height {height}: {exception.Message}";
              return false;
            }
          }

          return true;
        }

        internal bool TryCompareInstall(int numberCase, MutationInstall mutation, ref string message)
        {
          int heightInstalled = BlocksInserted.Count - Random.Next(BITCOIN_REORG_MARGIN + 2);
          (byte[] segment, Block block, byte[] bytesBlock)[] sweeps = new (byte[], Block, byte[])[COUNT_SEGMENTS];

          for (int height = heightInstalled - COUNT_SEGMENTS + 1; height <= heightInstalled; height++)
          {
            (Block block, byte[] bytesBlock) = BlocksInserted[height - 1];
            sweeps[height % COUNT_SEGMENTS] = (Accounts.SerializeSegmentAtHeight(height), block, bytesBlock);
          }

          int heightMutated = heightInstalled - Random.Next(COUNT_SEGMENTS - 1);
          int indexSweep = heightMutated % COUNT_SEGMENTS;
          (byte[] segmentMutated, Block blockMutated, byte[] bytesBlockMutated) = sweeps[indexSweep];

          if (mutation == MutationInstall.SegmentMismatching)
          {
            segmentMutated = [.. segmentMutated];
            segmentMutated[Random.Next(segmentMutated.Length)] ^= (byte)Random.Next(1, 256);
          }
          else if (mutation == MutationInstall.SegmentInvalid)
            segmentMutated = [.. segmentMutated, (byte)Random.Next(256)];
          else if (mutation == MutationInstall.SegmentForged)
            segmentMutated = ForgeSegment(segmentMutated, indexSweep, heightMutated);
          else if (mutation == MutationInstall.CarriedSpendMissing)
          {
            KeyAccount key = CreateKey();

            while (sweeps[GetIndexSegment(key.iD)].block.Header.Height >= heightMutated)
              key = CreateKey();

            TXBToken tXSpend = new()
            {
              KeyPublic = key.keyPublic,
              IDAccountSource = key.iD,
              LockTime = Random.Next()
            };

            tXSpend.TXOutputs.Add(new TXOutputP2PKH(1, CreateIDInSegment(Random.Next(COUNT_SEGMENTS))));
            Sign(tXSpend, key.keyPrivate);

            bytesBlockMutated = SerializeBlock(
              CreateBlock([.. blockMutated.TXs.Cast<TXBToken>(), tXSpend], heightMutated),
              blockMutated.Header.HashPrevious,
              ((BlockchainBToken.HeaderBToken)blockMutated.Header).HashAccounts);

            blockMutated = ParseBlockBytes(bytesBlockMutated, heightMutated);
          }

          if (mutation is MutationInstall.SegmentInvalid or MutationInstall.SegmentForged)
          {
            bytesBlockMutated = [.. bytesBlockMutated];
            SHA256.HashData(segmentMutated).CopyTo(bytesBlockMutated, 68);

            blockMutated = ParseBlockBytes(bytesBlockMutated, heightMutated);
          }

          sweeps[indexSweep] = (segmentMutated, blockMutated, bytesBlockMutated);

          List<byte> request = [.. VarInt.GetBytes(COUNT_SEGMENTS)];

          foreach ((byte[] segment, Block block, byte[] bytesBlock) in sweeps)
          {
            request.AddRange(VarInt.GetBytes(segment.Length));
            request.AddRange(segment);
            request.AddRange(BitConverter.GetBytes(block.Header.Height));
            request.AddRange(VarInt.GetBytes(bytesBlock.Length));
            request.AddRange(bytesBlock);
          }

          byte[] response = LeanModel.Call(FUNCTION_INSTALL, [.. request]);

          LiteDatabase liteDatabaseInstalled = CreateLiteDatabase();
          DatabaseAccounts accountsInstalled = new();
          accountsInstalled.Load(liteDatabaseInstalled);

          Dictionary<Header, Block> blocksSweep = sweeps.ToDictionary(s => s.block.Header, s => s.block);

          return IsOutcomeEqual(
            $"Install comparison, seed {Seed}, case {numberCase} with mutation {mutation} at height {heightMutated}, installed at height {heightInstalled}",
            () =>
            {
              foreach ((byte[] segment, Block block, _) in sweeps)
              {
                if (!SHA256.HashData(segment).IsAllBytesEqual(((BlockchainBToken.HeaderBToken)block.Header).HashAccounts))
                  throw new ProtocolException($"Segment for block at height {block.Header.Height} does not match its HashAccounts.");

                if (!DatabaseAccounts.IsSegmentValid(segment, block.Header.Height % COUNT_SEGMENTS))
                  throw new ProtocolException($"Segment committed by block at height {block.Header.Height} is invalid.");
              }

              liteDatabaseInstalled.RunTransaction(() => accountsInstalled.Install(
                [.. sweeps.Select(s => (s.segment, s.block.Header))],
                sweeps[heightInstalled % COUNT_SEGMENTS].block.Header,
                h => blocksSweep[h],
                out _));
            },
            response,
            () => SerializeAccounts(liteDatabaseInstalled),
            out _,
            ref message);
        }

        byte[] ForgeSegment(byte[] segment, int indexSegment, int height)
        {
          int index = 0;

          if (VarInt.GetInt(segment, ref index) == 0)
            return [
              .. VarInt.GetBytes(1),
              .. CreateIDInSegment(indexSegment),
              .. BitConverter.GetBytes(height),
              .. BitConverter.GetBytes(0),
              .. BitConverter.GetBytes((long)Random.Next(1, 1_000_000))];

          byte[] segmentForged = [.. segment];
          int indexBalance = index + 28;

          BitConverter.GetBytes(BitConverter.ToInt64(segmentForged, indexBalance) + Random.Next(1, 1_000_000)).CopyTo(segmentForged, indexBalance);

          return segmentForged;
        }

        void Append(Block block, byte[] bytesBlock)
        {
          BlocksInserted.Add((block, bytesBlock));
          TXsSpent.AddRange(block.TXs.Skip(1).Cast<TXBToken>());
        }

        (byte[] bytesBlock, MutationBlock mutation) CreateBlockRandom(MutationBlock mutation, int countSpendsMax)
        {
          int height = BlocksInserted.Count + 1;
          List<TXBToken> tXs = [];

          foreach (KeyAccount key in Keys.OrderBy(k => Random.Next()).Take(Random.Next(countSpendsMax + 1)))
            if (Accounts.LoadAccountNext(key.iD) is Account account)
              tXs.Add(CreateTXSpend(key, account, height, tXs.Count == 0 ? mutation : MutationBlock.None));

          if ((tXs.Count == 0 && mutation is MutationBlock.NonceWrong or MutationBlock.HeightAccountCreatedWrong or MutationBlock.SpendAboveBalance)
            || (TXsSpent.Count == 0 && mutation == MutationBlock.TXReplayed))
            mutation = MutationBlock.None;

          if (mutation == MutationBlock.TXReplayed)
            tXs.Add(TXsSpent[Random.Next(TXsSpent.Count)]);

          long valueCoinbase = GetBlockReward(height) + tXs.Sum(t => t.Fee) + Accounts.LoadRentSweep(height)
            + (mutation == MutationBlock.CoinbaseOffByOne ? 2 * Random.Next(2) - 1 : 0);

          List<TXOutputP2PKH> tXOutputs = [.. Enumerable.Range(0, Random.Next(4)).Select(i => new TXOutputP2PKH(Random.Next(1, 100), CreateIDRecipient(height)))];

          if (mutation is MutationBlock.AccountsAtLimit or MutationBlock.AccountsBeyondLimit)
          {
            int indexSegment = (height + COUNT_SEGMENTS / 2) % COUNT_SEGMENTS;
            (int[] countsAccount, long countAccountsMax) = Accounts.LoadCountsAccountsPerSegmentNext();
            long countAccountsNew = countAccountsMax - countsAccount[indexSegment] + (mutation == MutationBlock.AccountsBeyondLimit ? 1 : 0);

            tXOutputs.AddRange(Enumerable.Range(0, (int)countAccountsNew).Select(i => new TXOutputP2PKH(1, CreateIDInSegment(indexSegment))));
          }

          byte[] iDMiner = Random.Next(2) == 0 ? Keys[Random.Next(Keys.Count)].iD : CreateIDRecipient(height);
          tXOutputs.Insert(0, new TXOutputP2PKH(valueCoinbase - tXOutputs.Sum(o => o.Value), iDMiner));

          TXBToken tXCoinbase = new()
          {
            KeyPublic = Keys[Random.Next(Keys.Count)].keyPublic,
            HeightAccountCreated = height,
            LockTime = Random.Next()
          };

          tXCoinbase.TXOutputs.AddRange(tXOutputs);

          if (mutation == MutationBlock.LockTimeAnchorWrong)
            AddAnchor(tXCoinbase, height);
          else if (Random.Next(5) == 0)
            AddAnchor(tXCoinbase, height - 1);

          tXCoinbase.SerializeUnsigned();

          Block block = CreateBlock([tXCoinbase, .. tXs], height);
          byte[] hashAccounts;

          try
          {
            hashAccounts = Accounts.ComputeHash(block);
          }
          catch (ProtocolException)
          {
            hashAccounts = new byte[32];
          }

          if (mutation == MutationBlock.HashAccountsWrong)
            hashAccounts = SHA256.HashData(hashAccounts);

          byte[] bytesBlock = SerializeBlock(block, BlocksInserted.Count == 0 ? new byte[32] : BlocksInserted[^1].block.Header.Hash, hashAccounts);

          if (mutation == MutationBlock.ByteFlipped)
            bytesBlock[Random.Next(bytesBlock.Length)] ^= (byte)Random.Next(1, 256);

          return (bytesBlock, mutation);
        }

        TXBToken CreateTXSpend(KeyAccount key, Account account, int height, MutationBlock mutation)
        {
          long fee = Random.NextInt64(Math.Min(FEE, account.Balance) + 1);
          long value = mutation == MutationBlock.SpendAboveBalance ? account.Balance - fee + 1
            : Random.Next(4) == 0 ? account.Balance - fee
            : Random.NextInt64(account.Balance - fee + 1);

          TXBToken tX = new()
          {
            KeyPublic = key.keyPublic,
            IDAccountSource = key.iD,
            HeightAccountCreated = account.HeightAccountCreated + (mutation == MutationBlock.HeightAccountCreatedWrong ? 1 : 0),
            Nonce = account.Nonce + (mutation == MutationBlock.NonceWrong ? 2 * Random.Next(2) - 1 : 0),
            Fee = fee,
            LockTime = Random.Next()
          };

          tX.TXOutputs.Add(new TXOutputP2PKH(value, CreateIDRecipient(height)));

          if (Random.Next(5) == 0)
            AddAnchor(tX, height - 1);

          Sign(tX, key.keyPrivate);

          return tX;
        }

        KeyAccount CreateKey()
        {
          byte[] bytesKey = new byte[31];
          Random.NextBytes(bytesKey);

          string keyPrivate = (new BigInteger(bytesKey, isUnsigned: true) + 1).ToString();
          byte[] keyPublic = Crypto.GetKeyPublic(keyPrivate);

          return (keyPrivate, keyPublic, Crypto.ComputeHash160(keyPublic));
        }

        byte[] CreateIDRecipient(int height)
        {
          if (IDsRecipient.Count > 0 && Random.Next(2) == 0)
            return IDsRecipient[Random.Next(IDsRecipient.Count)];

          byte[] iD = CreateIDInSegment((height + Random.Next(COUNT_HEIGHTS_RECIPIENT)) % COUNT_SEGMENTS);
          IDsRecipient.Add(iD);

          return iD;
        }

        byte[] CreateIDInSegment(int indexSegment)
        {
          byte[] iD = new byte[20];
          Random.NextBytes(iD);

          int prefix = (indexSegment << SHIFT_INDEX_SEGMENT) | (iD[1] & ((1 << SHIFT_INDEX_SEGMENT) - 1));

          iD[0] = (byte)(prefix >> 8);
          iD[1] = (byte)prefix;

          return iD;
        }
      }
    }
  }
}
