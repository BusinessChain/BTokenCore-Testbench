using System.Security.Cryptography;

using BTokenCore;

using LiteDB;

namespace BTokenCore_Testbench;

internal partial class Testbench
{
  class TestMiner : Test_Testbench
  {
    internal TestMiner(Testbench testbench)
      : base(testbench)
    { }

    internal override bool TryRun(out string message)
    {
      message = "";

      return BlockchainMining.TestMineCoinbase(Testbench.Wallet, ref message)
        && BlockchainMining.TestMinePoolTXs(Testbench.Wallet, ref message)
        && BlockchainMining.TestFillBlock(Testbench.Wallet, ref message)
        && BlockchainMining.TestAnchorFunding(Testbench.Wallet, ref message)
        && BlockchainMining.TestMissedReplacement(Testbench.Wallet, ref message)
        && BlockchainMining.TestCandidateExpiry(Testbench.Wallet, ref message)
        && BlockchainMining.TestInsertedRemoval(Testbench.Wallet, ref message)
        && BlockchainMining.TestBurntSlot(Testbench.Wallet, ref message)
        && BlockchainMining.TestLosingAnchor(Testbench.Wallet, ref message)
        && BlockchainMining.TestWithheldRun(Testbench.Wallet, ref message)
        && BlockchainMining.TestLateTie(Testbench.Wallet, ref message)
        && BlockchainMining.TestLateBehind(Testbench.Wallet, ref message)
        && BlockchainMining.TestLateRun(Testbench.Wallet, ref message)
        && BlockchainMining.TestTimerTick(Testbench.Wallet, ref message)
        && BlockchainMining.TestBlankWindow(Testbench.Wallet, ref message)
        && BlockchainMining.TestOwnMiss(Testbench.Wallet, ref message)
        && BlockchainMining.TestTimerStop(Testbench.Wallet, ref message)
        && BlockchainMining.TestKeyKept(Testbench.Wallet, ref message)
        && BlockchainMining.TestKeyChanged(Testbench.Wallet, ref message)
        && BlockchainMining.TestOccupiedOutput(Testbench.Wallet, ref message);
    }

    class BlockchainMining : BlockchainTestbench
    {
      const string NAME_TOKEN = "TestMiner";
      const int LENGTH_ANCHOR = 10 + 148 + 9 + TXOutputTokenAnchor.LENGTH_SCRIPT_ANCHOR_TOKEN + 34;
      const long BUDGET_TICKING = 600_000;
      const long BUDGET_IDLE = 1;
      const int SECONDS_TIMEOUT_TIMER = 3;
      const int SECONDS_TIMEOUT_RECEIVE = 10;
      const int COUNT_ACCOUNTS_MAX = 100;
      const int INDEX_SEGMENT_MIN_WALLET_TEMP = 16;
      const string IP_PEER_BITCOIN = "10.0.5.1";
      const uint PROTOCOL_VERSION_PEER = 1;
      const string COMMAND_VERSION = "version";
      const string COMMAND_VERACK = "verack";

      MinerTestbench MinerTestbench;
      BlockchainBitcoin.TXBitcoin TXFunding;

      BlockchainMining(LiteDatabase liteDatabase, BlockchainParentFake blockchainParent)
        : base(NAME_TOKEN, liteDatabase, blockchainParent)
      { }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestMineCoinbase(Wallet wallet, ref string message)
      {
        Console.WriteLine("  1. Mine Coinbase: Insert a coinbase-only mined block after its anchor.");

        const string NAME_CASE = "Mine coinbase";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message)
          || !blockchain.TryCreateAccountsSwept(NAME_CASE, ledger, wallet, 1, ref message))
          return false;

        long valueExpected = GetBlockReward(ledger.GetHeightTip() + 1) + ledger.GetRentNext();

        return blockchain.TryMineBlock(NAME_CASE, out Block block, ref message)
          && blockchain.IsBlockMinedCorrect(NAME_CASE, block, [], valueExpected, ref message);
      }

      // Counter-tested 2026-11-14 03:57
      internal static bool TestMinePoolTXs(Wallet wallet, ref string message)
      {
        Console.WriteLine("  2. Mine PoolTXs: Include ranked pool TXs, pay their fees, empty the pool.");

        const string NAME_CASE = "Mine pool TXs";
        const int COUNT_TXS = 3;

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message))
          return false;

        List<Wallet> walletsSource = [.. Enumerable.Range(0, COUNT_TXS).Select(_ => CreateWallet())];

        if (!ledger.TryInsertBlock($"{NAME_CASE}, coinbase funding {COUNT_TXS} source accounts", [ledger.CreateCoinbase(wallet, CreateIDAccount(1000, 1), 0, [.. walletsSource.Select(w => new TXOutputP2PKH(VALUE_FUNDING, w.Hash160KeyPublicReceiving))])], isValidExpected: true, null, ref message)
          || !blockchain.TryDeliverBlocksLedgerNew(NAME_CASE, ledger, ref message)
          || !blockchain.TryAddSpends(NAME_CASE, ledger, walletsSource, [.. Enumerable.Repeat<(int, int?)>((0, null), COUNT_TXS)], out List<TXBToken> tXsCreated, ref message))
          return false;

        List<TXBToken> tXsRanked = [.. tXsCreated.OrderByDescending(t => (double)t.Fee / t.TXRaw.Length)];

        long valueExpected = GetBlockReward(ledger.GetHeightTip() + 1) + ledger.GetRentNext() + tXsRanked.Sum(t => t.Fee);

        if (!blockchain.TryMineBlock(NAME_CASE, out Block block, ref message)
          || !blockchain.IsBlockMinedCorrect(NAME_CASE, block, tXsRanked, valueExpected, ref message))
          return false;

        if (blockchain.GetHashesTXNotInPool(tXsRanked.Select(t => t.Hash).ToList()).Count == COUNT_TXS)
          return true;

        message = $"{NAME_CASE}: the pool still holds mined TXs after the block's insertion.";
        return false;
      }

      // Counter-tested 2026-11-14 03:57
      internal static bool TestFillBlock(Wallet wallet, ref string message)
      {
        Console.WriteLine("  3. Fill Block: Fill one block to its byte limit from a larger pool.");

        return IsBlockFilled(wallet, "Fill block, fitting TXs flush with the byte limit", isFlush: true, ref message)
          && IsBlockFilled(wallet, "Fill block, next TX one byte over the byte limit", isFlush: false, ref message);
      }

      static bool IsBlockFilled(Wallet wallet, string nameCase, bool isFlush, ref string message)
      {
        const int COUNT_OUTPUTS_NEXT = 1501;
        const int LENGTH_OUTPUT_P2PKH = 34;
        const int LENGTH_SIGNATURE_MIN = 70;
        const int COUNT_TXS_MAX_ACCOUNT = 25;
        const int COUNT_TXS_FITTING_MIN = 15;

        if (!TryStartNode(wallet, nameCase, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message))
          return false;

        int countBytesTXsMax = blockchain.SizeBlockMax - BlockchainBToken.HeaderBToken.COUNT_HEADER_BYTES - VarInt.GetBytes(int.MaxValue).Length - TXBToken.LENGTH_TX_COINBASE;
        int lengthTXBase = TXBToken.LENGTH_TX_COINBASE - 1 - LENGTH_OUTPUT_P2PKH + VarInt.GetBytes(COUNT_OUTPUTS_NEXT).Length + 1 + LENGTH_SIGNATURE_MIN;
        int lengthTXNext = lengthTXBase + LENGTH_OUTPUT_P2PKH * COUNT_OUTPUTS_NEXT;
        int countBytesFitting = isFlush ? countBytesTXsMax : countBytesTXsMax - lengthTXNext + 1;

        int countTXsFittingPlanned = Enumerable.Range(COUNT_TXS_FITTING_MIN, COUNT_TXS_MAX_ACCOUNT - 1 - COUNT_TXS_FITTING_MIN)
          .LastOrDefault(n => (countBytesFitting - n * lengthTXBase) % LENGTH_OUTPUT_P2PKH <= n);

        if (countTXsFittingPlanned == 0)
        {
          message = $"{nameCase}: no count of fitting TXs sums to exactly {countBytesFitting} bytes.";
          return false;
        }

        int countSignaturesLonger = (countBytesFitting - countTXsFittingPlanned * lengthTXBase) % LENGTH_OUTPUT_P2PKH;
        int countOutputs = (countBytesFitting - countTXsFittingPlanned * lengthTXBase) / LENGTH_OUTPUT_P2PKH;

        List<(int, int?)> specsTX = [.. Enumerable.Range(0, countTXsFittingPlanned)
          .Select(i => countOutputs / countTXsFittingPlanned + (i < countOutputs % countTXsFittingPlanned ? 1 : 0))
          .Select((c, i) => (c - 1, (int?)(lengthTXBase + LENGTH_OUTPUT_P2PKH * c + (i < countSignaturesLonger ? 1 : 0))))];

        specsTX.Add((COUNT_OUTPUTS_NEXT - 1, lengthTXNext));
        specsTX.Add((COUNT_OUTPUTS_NEXT - 1, lengthTXNext));

        if (!blockchain.TryAddSpends(nameCase, ledger, [wallet], specsTX, out List<TXBToken> tXsCreated, ref message))
          return false;

        if (tXsCreated.Sum(t => t.TXRaw.Length) <= blockchain.SizeBlockMax)
        {
          message = $"{nameCase}: the pool holds only {tXsCreated.Sum(t => t.TXRaw.Length)} bytes, not more than SizeBlockMax {blockchain.SizeBlockMax}.";
          return false;
        }

        long rent = ledger.GetRentNext();
        int heightMined = ledger.GetHeightTip() + 1;

        if (!blockchain.TryMineBlock(nameCase, out Block block, ref message))
          return false;

        if (block.Buffer.Length > blockchain.SizeBlockMax)
        {
          message = $"{nameCase}: the mined block at height {heightMined} takes {block.Buffer.Length} bytes, more than SizeBlockMax {blockchain.SizeBlockMax}.";
          return false;
        }

        int countTXsMined = block.TXs.Count - 1;
        int countTXsFitting = Enumerable.Range(1, tXsCreated.Count).Count(c => tXsCreated.Take(c).Sum(t => t.TXRaw.Length) <= countBytesTXsMax);

        if (countTXsMined != countTXsFitting)
        {
          message = $"{nameCase}: the mined block holds {countTXsMined} pool TXs, expected the {countTXsFitting} pool TXs in nonce order fitting beside header and coinbase.";
          return false;
        }

        List<TXBToken> tXsExpected = tXsCreated.Take(countTXsMined).ToList();

        return blockchain.IsBlockMinedCorrect(nameCase, block, tXsExpected, GetBlockReward(heightMined) + rent + tXsExpected.Sum(t => t.Fee), ref message);
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestAnchorFunding(Wallet wallet, ref string message)
      {
        Console.WriteLine("  4. Anchor Funding: Spend the funded output, confirm, fund the next anchor from change.");

        const string NAME_CASE = "Anchor funding";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        blockchain.SetFeeAnchor();

        if (!blockchain.MinerTestbench.TryMineAnchor(NAME_CASE, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXAnchor, ref message)
          || !blockchain.IsAnchorSpending($"{NAME_CASE}, first anchor", tXAnchor, blockchain.TXFunding.Hash, 0, FEE_ANCHOR, ref message))
          return false;

        if (tXAnchor.TXOutputs.Count != 2
          || tXAnchor.TXOutputs[1] is not TXOutputP2PKH outputChange
          || outputChange.Value != VALUE_FUNDING - FEE_ANCHOR
          || !outputChange.IDAccount.IsAllBytesEqual(blockchain.MinerTestbench.Anchorer.Wallet.Hash160KeyPublicReceiving))
        {
          message = $"{NAME_CASE}: the first anchor lacks a change output of {VALUE_FUNDING - FEE_ANCHOR} to the anchorer's wallet.";
          return false;
        }

        if (!blockchain.TryInsertAnchored(NAME_CASE, tXAnchor, out _, ref message))
          return false;

        if (blockchain.IsAnchorUnconfirmed(tXAnchor) || blockchain.MinerTestbench.Anchorer.CountAnchorsMissed(DateTime.MaxValue) != 0)
        {
          message = $"{NAME_CASE}: the anchor mined into the Bitcoin block is not confirmed.";
          return false;
        }

        return blockchain.MinerTestbench.TryMineAnchor($"{NAME_CASE}, next anchor", () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXAnchorNext, ref message)
          && blockchain.IsAnchorSpending($"{NAME_CASE}, next anchor", tXAnchorNext, tXAnchor.Hash, 1, FEE_ANCHOR, ref message);
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestMissedReplacement(Wallet wallet, ref string message)
      {
        Console.WriteLine("  5. Missed Replacement: Replace a missed anchor with raised fee, unless unaffordable.");

        const string NAME_CASE = "Missed replacement";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        blockchain.SetFeeAnchor();

        string nameCasePending = $"{NAME_CASE}, anchor at the Bitcoin tip kept";

        if (!blockchain.MinerTestbench.TryMineAnchor(NAME_CASE, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXMissed, ref message)
          || !blockchain.MinerTestbench.TryMineAnchor(nameCasePending, blockchain.ReplaceAnchorsMissed, out BlockchainBitcoin.TXBitcoin tXPending, ref message))
          return false;

        if (!tXPending.Hash.IsAllBytesEqual(tXMissed.Hash))
        {
          message = $"{nameCasePending}: the mining round replacing missed anchors replaced the anchor built on the Bitcoin tip.";
          return false;
        }

        if (!blockchain.TryMissAnchor(NAME_CASE, [], 1, ref message))
          return false;

        long feeReplacement = Math.Max(FEE_ANCHOR, tXMissed.Fee + LENGTH_ANCHOR);
        string nameCaseReplaced = $"{NAME_CASE}, anchor replaced";

        if (!blockchain.MinerTestbench.TryMineAnchor(nameCaseReplaced, blockchain.ReplaceAnchorsMissed, out BlockchainBitcoin.TXBitcoin tXReplacement, ref message)
          || !blockchain.IsAnchorSpending(nameCaseReplaced, tXReplacement, blockchain.TXFunding.Hash, 0, feeReplacement, ref message))
          return false;

        if (blockchain.IsAnchorUnconfirmed(tXMissed))
        {
          message = $"{nameCaseReplaced}: the missed anchor is still an own unconfirmed TX.";
          return false;
        }

        if (tXReplacement.TXOutputs.OfType<TXOutputTokenAnchor>().Single().HashBlockReferenced.IsAllBytesEqual(tXMissed.TXOutputs.OfType<TXOutputTokenAnchor>().Single().HashBlockReferenced))
        {
          message = $"{nameCaseReplaced}: the replacement references the block of the missed anchor, expected a newly mined block.";
          return false;
        }

        if (!blockchain.TryInsertAnchored(nameCaseReplaced, tXReplacement, out _, ref message))
          return false;

        const string NAME_CASE_UNAFFORDABLE = "Missed replacement, output not covering the raised fee";

        if (!TryStartNode(wallet, NAME_CASE_UNAFFORDABLE, FEE_ANCHOR + LENGTH_ANCHOR - 1, out BlockchainMining blockchainPoor, out _, ref message))
          return false;

        blockchainPoor.SetFeeAnchor();

        if (!blockchainPoor.MinerTestbench.TryMineAnchor(NAME_CASE_UNAFFORDABLE, () => blockchainPoor.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXMissedPoor, ref message)
          || !blockchainPoor.TryMissAnchor(NAME_CASE_UNAFFORDABLE, [], 1, ref message)
          || !IsAccepted($"{NAME_CASE_UNAFFORDABLE}, mining round replacing missed anchors", blockchainPoor.ReplaceAnchorsMissed, ref message))
          return false;

        List<BlockchainBitcoin.TXBitcoin> anchorsPoor = blockchainPoor.MinerTestbench.Anchorer.GetAnchorsUnconfirmed();

        if (anchorsPoor.Count == 1 && anchorsPoor[0].Hash.IsAllBytesEqual(tXMissedPoor.Hash))
          return true;

        message = $"{NAME_CASE_UNAFFORDABLE}: the mining round replacing missed anchors created an anchor the output cannot pay.";
        return false;
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestCandidateExpiry(Wallet wallet, ref string message)
      {
        Console.WriteLine("  6. Candidate Expiry: Prune missed and replaced candidates after the reorg margin.");

        const string NAME_CASE = "Candidate expiry";
        const int COUNT_REPLACEMENTS = 2;

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        blockchain.SetFeeAnchor();

        if (!blockchain.MinerTestbench.TryMineAnchor(NAME_CASE, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXAnchor, ref message))
          return false;

        List<int> lockTimes = [tXAnchor.LockTime];

        for (int i = 0; i < COUNT_REPLACEMENTS; i++)
        {
          if (!blockchain.TryMissAnchor(NAME_CASE, [], 1, ref message)
            || !blockchain.MinerTestbench.TryMineAnchor($"{NAME_CASE}, replacement {i + 1}", blockchain.ReplaceAnchorsMissed, out tXAnchor, ref message))
            return false;

          lockTimes.Add(tXAnchor.LockTime);
        }

        while (true)
        {
          int heightParent = blockchain.ParentFake.GetHeight();
          int countExpected = lockTimes.Count(l => l > heightParent - BITCOIN_REORG_MARGIN);
          int countStored = blockchain.BlocksStoredAwaitingAnchor.Count();

          if (countStored != countExpected)
          {
            message = $"{NAME_CASE}: at Bitcoin height {heightParent} the store holds {countStored} candidates, expected {countExpected} with LockTimes {string.Join(", ", lockTimes)}.";
            return false;
          }

          if (countExpected == 0)
            return true;

          blockchain.ParentFake.MineBlock([]);
        }
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestInsertedRemoval(Wallet wallet, ref string message)
      {
        Console.WriteLine("  7. Inserted Removal: Remove the inserted candidate at once, its missed rival after the margin.");

        const string NAME_CASE = "Inserted removal";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        blockchain.SetFeeAnchor();

        if (!blockchain.MinerTestbench.TryMineAnchor(NAME_CASE, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXMissed, ref message)
          || !blockchain.TryMissAnchor(NAME_CASE, [], 1, ref message)
          || !blockchain.MinerTestbench.TryMineAnchor($"{NAME_CASE}, replacement", blockchain.ReplaceAnchorsMissed, out BlockchainBitcoin.TXBitcoin tXReplacement, ref message))
          return false;

        byte[] hashMissed = tXMissed.TXOutputs.OfType<TXOutputTokenAnchor>().Single().HashBlockReferenced;
        byte[] hashReplacement = tXReplacement.TXOutputs.OfType<TXOutputTokenAnchor>().Single().HashBlockReferenced;

        if (blockchain.BlocksStoredAwaitingAnchor.Count() != 2)
        {
          message = $"{NAME_CASE}: the store holds {blockchain.BlocksStoredAwaitingAnchor.Count()} candidates before the insertion, expected the missed and the replacing one.";
          return false;
        }

        if (!blockchain.TryInsertAnchored(NAME_CASE, tXReplacement, out _, ref message))
          return false;

        if (blockchain.BlocksStoredAwaitingAnchor.FindById(hashReplacement) != null
          || blockchain.BlocksStoredAwaitingAnchor.FindById(hashMissed) == null)
        {
          message = $"{NAME_CASE}: after the insertion the store must hold the missed candidate but not the inserted one.";
          return false;
        }

        while (blockchain.ParentFake.GetHeight() < tXMissed.LockTime + BITCOIN_REORG_MARGIN - 1)
          blockchain.ParentFake.MineBlock([]);

        if (blockchain.BlocksStoredAwaitingAnchor.FindById(hashMissed) == null)
        {
          message = $"{NAME_CASE}: the store dropped the missed candidate less than {BITCOIN_REORG_MARGIN} Bitcoin blocks after its LockTime.";
          return false;
        }

        blockchain.ParentFake.MineBlock([]);

        if (blockchain.BlocksStoredAwaitingAnchor.Count() == 0)
          return true;

        message = $"{NAME_CASE}: the store still holds {blockchain.BlocksStoredAwaitingAnchor.Count()} candidates {BITCOIN_REORG_MARGIN} Bitcoin blocks after the missed LockTime.";
        return false;
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestBurntSlot(Wallet wallet, ref string message)
      {
        Console.WriteLine("  8. Burnt Slot: Replacement anchor wins after a withheld anchor winner.");

        const string NAME_CASE = "Burnt slot";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message)
          || !blockchain.TryCreateAccountsSwept(NAME_CASE, ledger, wallet, 2, ref message))
          return false;

        blockchain.SetFeeAnchor();

        TXOutputTokenAnchor anchorWithheld = BlockchainParentFake.CreateAnchor(RandomNumberGenerator.GetBytes(32), blockchain.ChainRoot.HeaderTipBlockchain.Hash);

        return blockchain.TryWinSlotAfterWithheld(NAME_CASE, ledger, anchorWithheld, ref message)
          && blockchain.TryMineBlock($"{NAME_CASE}, block mined on the replacement", out _, ref message);
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestLateTie(Wallet wallet, ref string message)
      {
        Console.WriteLine("  11. Late Tie: Keep the honest tip when the withheld block arrives.");

        const string NAME_CASE = "Late tie";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message)
          || !TryCreateBlocksWithheld(NAME_CASE, ledger, wallet, 1, out List<Block> blocksWithheld, ref message))
          return false;

        blockchain.SetFeeAnchor();

        Block blockWithheld = blocksWithheld[0];
        TXOutputTokenAnchor anchorWithheld = BlockchainParentFake.CreateAnchor(blockWithheld.Header.Hash, blockWithheld.Header.HashPrevious);

        if (!blockchain.TryWinSlotAfterWithheld(NAME_CASE, ledger, anchorWithheld, ref message))
          return false;

        blockchain.ReceiveBlock(blockWithheld);

        string nameCaseLate = $"{NAME_CASE}, withheld block arrived after the replacement";

        return blockchain.IsSynchronized(ledger, nameCaseLate, ledger.GetHeightTip(), ref message)
          && blockchain.IsRequestingNoBlock(nameCaseLate, ref message)
          && blockchain.TryMineBlock($"{NAME_CASE}, block mined on the replacement", out _, ref message);
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestLateBehind(Wallet wallet, ref string message)
      {
        Console.WriteLine("  12. Late Behind: Ignore an unrequested withheld block behind the honest fork.");

        const string NAME_CASE = "Late behind";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message)
          || !TryCreateBlocksWithheld(NAME_CASE, ledger, wallet, 1, out List<Block> blocksWithheld, ref message))
          return false;

        blockchain.SetFeeAnchor();

        Block blockWithheld = blocksWithheld[0];
        TXOutputTokenAnchor anchorWithheld = BlockchainParentFake.CreateAnchor(blockWithheld.Header.Hash, blockWithheld.Header.HashPrevious);
        string nameCaseNext = $"{NAME_CASE}, block mined on the replacement";

        if (!blockchain.TryWinSlotAfterWithheld(NAME_CASE, ledger, anchorWithheld, ref message, isRequestingWithheld: false)
          || !blockchain.MinerTestbench.TryMineAnchor(nameCaseNext, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXNext, ref message)
          || !blockchain.TryInsertAnchoredSynchronized(nameCaseNext, ledger, tXNext, ref message))
          return false;

        blockchain.ReceiveBlock(blockWithheld);

        string nameCaseLate = $"{NAME_CASE}, unrequested withheld block arrived behind the honest fork";

        return blockchain.IsSynchronized(ledger, nameCaseLate, ledger.GetHeightTip(), ref message)
          && blockchain.IsRequestingNoBlock(nameCaseLate, ref message);
      }

      bool TryWinSlotAfterWithheld(string nameCase, Ledger ledger, TXOutputTokenAnchor anchorWithheld, ref string message, bool isRequestingWithheld = true)
      {
        int heightTip = GetHeight();
        string nameCaseWithheld = $"{nameCase}, slot won by the withheld block";
        string nameCaseReplaced = $"{nameCase}, replacement anchor";

        return MinerTestbench.TryMineAnchor(nameCase, () => MinerTestbench.Miner.MineBlock(0), out _, ref message)
          && TryMissAnchor(nameCaseWithheld, [], 1, ref message, anchorWithheld)
          && IsAtHeight(nameCaseWithheld, heightTip, ref message)
          && (!isRequestingWithheld || IsRequestingBlock(nameCaseWithheld, anchorWithheld.HashBlockReferenced, ref message))
          && MinerTestbench.TryMineAnchor(nameCaseReplaced, ReplaceAnchorsMissed, out BlockchainBitcoin.TXBitcoin tXReplacement, ref message)
          && TryInsertAnchoredSynchronized(nameCaseReplaced, ledger, tXReplacement, ref message)
          && IsRequestingNoBlock(nameCaseReplaced, ref message);
      }

      static bool TryCreateBlocksWithheld(string nameCase, Ledger ledger, Wallet wallet, int countBlocks, out List<Block> blocksWithheld, ref string message)
      {
        blocksWithheld = null;
        int heightTip = ledger.GetHeightTip();

        if (!TryInsertCoinbasesUpTo(ledger, wallet, CreateIDAccount(1003, 4), heightTip + countBlocks, ref message))
          return false;

        blocksWithheld = ledger.GetBlocksInserted().Where(b => b.Header.Height > heightTip).ToList();

        while (ledger.GetHeightTip() > heightTip)
          if (!ledger.TryRollBack($"{nameCase}, withheld block removed from the Ledger", out _, ref message))
            return false;

        return true;
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestLosingAnchor(Wallet wallet, ref string message)
      {
        Console.WriteLine("  9. Losing Anchor: Fund the next anchor from a mined losing anchor.");

        const string NAME_CASE = "Losing anchor";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message))
          return false;

        blockchain.SetFeeAnchor();

        int heightTip = blockchain.GetHeight();
        TXOutputTokenAnchor anchorWithheld = BlockchainParentFake.CreateAnchor(RandomNumberGenerator.GetBytes(32), blockchain.ChainRoot.HeaderTipBlockchain.Hash);

        if (!blockchain.MinerTestbench.TryMineAnchor(NAME_CASE, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXLosing, ref message)
          || !blockchain.TryMissAnchor(NAME_CASE, [tXLosing], 0, ref message, anchorWithheld)
          || !blockchain.IsAtHeight($"{NAME_CASE}, slot won by the withheld block", heightTip, ref message))
          return false;

        if (blockchain.IsAnchorUnconfirmed(tXLosing))
        {
          message = $"{NAME_CASE}: the losing anchor mined into the Bitcoin block is not confirmed.";
          return false;
        }

        string nameCaseNext = $"{NAME_CASE}, next anchor";

        return blockchain.MinerTestbench.TryMineAnchor(nameCaseNext, () => blockchain.MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXNext, ref message)
          && blockchain.IsAnchorSpending(nameCaseNext, tXNext, tXLosing.Hash, 1, FEE_ANCHOR, ref message)
          && blockchain.TryInsertAnchoredSynchronized(nameCaseNext, ledger, tXNext, ref message)
          && blockchain.IsRequestingNoBlock(nameCaseNext, ref message);
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestWithheldRun(Wallet wallet, ref string message)
      {
        Console.WriteLine("  10. Withheld Run: Honest block outruns two withheld anchor winners.");

        const string NAME_CASE = "Withheld run";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message))
          return false;

        blockchain.SetFeeAnchor();

        TXOutputTokenAnchor anchorWithheldFirst = BlockchainParentFake.CreateAnchor(RandomNumberGenerator.GetBytes(32), blockchain.ChainRoot.HeaderTipBlockchain.Hash);
        TXOutputTokenAnchor anchorWithheldSecond = BlockchainParentFake.CreateAnchor(RandomNumberGenerator.GetBytes(32), anchorWithheldFirst.HashBlockReferenced);

        return blockchain.TryOutrunWithheldRun(NAME_CASE, ledger, anchorWithheldFirst, anchorWithheldSecond, ref message);
      }

      // Counter-tested 2026-11-14 03:57
      internal static bool TestLateRun(Wallet wallet, ref string message)
      {
        Console.WriteLine("  13. Late Run: Keep the honest tip when two withheld blocks tie.");

        const string NAME_CASE = "Late run";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message)
          || !TryCreateBlocksWithheld(NAME_CASE, ledger, wallet, 2, out List<Block> blocksWithheld, ref message))
          return false;

        blockchain.SetFeeAnchor();

        TXOutputTokenAnchor anchorWithheldFirst = BlockchainParentFake.CreateAnchor(blocksWithheld[0].Header.Hash, blocksWithheld[0].Header.HashPrevious);
        TXOutputTokenAnchor anchorWithheldSecond = BlockchainParentFake.CreateAnchor(blocksWithheld[1].Header.Hash, blocksWithheld[1].Header.HashPrevious);

        if (!blockchain.TryOutrunWithheldRun(NAME_CASE, ledger, anchorWithheldFirst, anchorWithheldSecond, ref message))
          return false;

        string nameCaseLate = $"{NAME_CASE}, both withheld blocks arrived at the same height as the honest fork";

        if (!Task.Run(() => blocksWithheld.ForEach(blockchain.ReceiveBlock)).Wait(TimeSpan.FromSeconds(SECONDS_TIMEOUT_RECEIVE)))
        {
          message = $"{nameCaseLate}: receiving the withheld blocks did not finish within {SECONDS_TIMEOUT_RECEIVE} seconds.";
          return false;
        }

        if (blockchain.ChainRoot.FindInTree(chain => chain != blockchain.ChainRoot && chain.HeaderTipBlockchain?.Hash.IsAllBytesEqual(blocksWithheld[1].Header.Hash) == true ? chain : null) == null)
        {
          message = $"{nameCaseLate}: no fork holds the withheld blocks up to {blocksWithheld[1].Header.Hash.ToHexString()}.";
          return false;
        }

        return blockchain.IsSynchronized(ledger, nameCaseLate, ledger.GetHeightTip(), ref message)
          && blockchain.IsRequestingNoBlock(nameCaseLate, ref message);
      }

      bool TryOutrunWithheldRun(string nameCase, Ledger ledger, TXOutputTokenAnchor anchorWithheldFirst, TXOutputTokenAnchor anchorWithheldSecond, ref string message)
      {
        int heightTip = GetHeight();
        string nameCaseReplaced = $"{nameCase}, replacement anchor";
        string nameCaseTaller = $"{nameCaseReplaced}, taller placeholder fork";
        string nameCaseNext = $"{nameCase}, next block as tall as the placeholder fork";

        if (!MinerTestbench.TryMineAnchor(nameCase, () => MinerTestbench.Miner.MineBlock(0), out _, ref message)
          || !TryMissAnchor($"{nameCase}, first withheld slot", [], 1, ref message, anchorWithheldFirst)
          || !TryMissAnchor($"{nameCase}, second withheld slot", [], 1, ref message, anchorWithheldSecond)
          || !IsAtHeight($"{nameCase}, two slots won by withheld blocks", heightTip, ref message)
          || !MinerTestbench.TryMineAnchor(nameCaseReplaced, ReplaceAnchorsMissed, out BlockchainBitcoin.TXBitcoin tXReplacement, ref message)
          || !TryInsertAnchoredSynchronized(nameCaseReplaced, ledger, tXReplacement, ref message)
          || !IsRequestingBlock(nameCaseTaller, anchorWithheldFirst.HashBlockReferenced, ref message)
          || !IsRequestingBlock(nameCaseTaller, anchorWithheldSecond.HashBlockReferenced, ref message)
          || !MinerTestbench.TryMineAnchor(nameCaseNext, () => MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXNext, ref message)
          || !TryInsertAnchoredSynchronized(nameCaseNext, ledger, tXNext, ref message))
          return false;

        ExpireRequestsHedged();

        return IsRequestingNoBlock($"{nameCaseNext}, requests hedged after their delay", ref message);
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestTimerTick(Wallet wallet, ref string message)
      {
        Console.WriteLine("  14. Timer Tick: Tick mines anchors on the inserted tip.");

        const string NAME_CASE = "Timer tick";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out Ledger ledger, ref message))
          return false;

        blockchain.RunLocked(() => blockchain.MinerTestbench.Miner.StartMining(BUDGET_TICKING)).Wait();

        try
        {
          string nameCaseNext = $"{NAME_CASE}, tick after the insertion";

          return blockchain.TryAwaitAnchor($"{NAME_CASE}, first tick", out BlockchainBitcoin.TXBitcoin tXAnchor, ref message)
            && blockchain.IsPassedLocked((ref string m) => blockchain.TryInsertAnchoredSynchronized($"{NAME_CASE}, first anchor inserted", ledger, tXAnchor, ref m), ref message)
            && blockchain.TryAwaitAnchor(nameCaseNext, out BlockchainBitcoin.TXBitcoin tXAnchorNext, ref message)
            && blockchain.IsAnchorOnTip(nameCaseNext, tXAnchorNext, ref message);
        }
        finally
        {
          blockchain.RunLocked(blockchain.MinerTestbench.Miner.StopMining).Wait();
        }
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestBlankWindow(Wallet wallet, ref string message)
      {
        Console.WriteLine("  15. Blank Window: Foreign winner delays the replacement five seconds.");

        return IsMissReplaced(wallet, "Blank window, ticking timer", BUDGET_TICKING, isWinnerForeign: true, ref message)
          && IsMissReplaced(wallet, "Blank window, replacement timer alone", BUDGET_IDLE, isWinnerForeign: true, ref message);
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestOwnMiss(Wallet wallet, ref string message)
      {
        Console.WriteLine("  16. Own Miss: Replace an own missed anchor at once.");

        return IsMissReplaced(wallet, "Own miss", BUDGET_IDLE, isWinnerForeign: false, ref message);
      }

      static bool IsMissReplaced(Wallet wallet, string nameCase, long budget, bool isWinnerForeign, ref string message)
      {
        const int SECONDS_WINDOW_BLANK_CHECKED = 4;
        const int SECONDS_REPLACEMENT_AT_ONCE = 1;

        if (!TryStartNode(wallet, nameCase, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        blockchain.RunLocked(() => blockchain.MinerTestbench.Miner.StartMining(budget)).Wait();

        try
        {
          BlockchainBitcoin.TXBitcoin tXMissed = null;

          if (!blockchain.IsPassedLocked((ref string m) => blockchain.MinerTestbench.TryMineAnchor(nameCase, () => blockchain.MinerTestbench.Miner.MineBlock(0), out tXMissed, ref m), ref message))
            return false;

          TXOutputTokenAnchor[] anchorsWinner = isWinnerForeign
            ? [BlockchainParentFake.CreateAnchor(RandomNumberGenerator.GetBytes(32), tXMissed.TXOutputs.OfType<TXOutputTokenAnchor>().Single().HashBlockPreviousReferenced)]
            : [];

          blockchain.RunLocked(() => blockchain.ParentFake.MineBlock([], anchorsWinner)).Wait();

          if (!isWinnerForeign)
            return blockchain.IsMissedReplaced($"{nameCase}, replacement after a Bitcoin block without anchor winner", tXMissed, SECONDS_REPLACEMENT_AT_ONCE, ref message);

          string messageEarly = "";

          if (blockchain.TryAwaitAnchor($"{nameCase}, inside the blank window", out _, ref messageEarly, SECONDS_WINDOW_BLANK_CHECKED))
          {
            message = $"{nameCase}: an anchor appeared within {SECONDS_WINDOW_BLANK_CHECKED} seconds after the foreign winner, inside the blank window.";
            return false;
          }

          return blockchain.IsMissedReplaced($"{nameCase}, replacement after the blank window", tXMissed, SECONDS_TIMEOUT_TIMER, ref message);
        }
        finally
        {
          blockchain.RunLocked(blockchain.MinerTestbench.Miner.StopMining).Wait();
        }
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestTimerStop(Wallet wallet, ref string message)
      {
        Console.WriteLine("  17. Timer Stop: A throwing mining round stops the timers.");

        const string NAME_CASE = "Timer stop";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        blockchain.RunLocked(() => blockchain.MinerTestbench.Anchorer.IsAnchorFailingOnce = true).Wait();
        blockchain.RunLocked(() => blockchain.MinerTestbench.Miner.StartMining(BUDGET_TICKING)).Wait();

        try
        {
          if (!SpinWait.SpinUntil(
            () => !blockchain.RunLocked(() => blockchain.MinerTestbench.Anchorer.IsAnchorFailingOnce).Result,
            TimeSpan.FromSeconds(SECONDS_TIMEOUT_TIMER)))
          {
            message = $"{NAME_CASE}: no mining round ran within {SECONDS_TIMEOUT_TIMER} seconds.";
            return false;
          }

          string messageIgnored = "";

          if (!blockchain.TryAwaitAnchor($"{NAME_CASE}, after the throwing round", out _, ref messageIgnored))
            return true;

          message = $"{NAME_CASE}: mining continued after a throwing round.";
          return false;
        }
        finally
        {
          blockchain.RunLocked(blockchain.MinerTestbench.Miner.StopMining).Wait();
        }
      }

      // Counter-tested 2026-11-14 03:43
      internal static bool TestKeyKept(Wallet wallet, ref string message)
      {
        Console.WriteLine("  18. Key Kept: Coinbase keeps the receiving key while CanReceive accepts it.");

        return IsKeyKept(wallet, "Key kept, segment with room", isAccountKeyCreated: false, 0, ref message)
          && IsKeyKept(wallet, "Key kept, last free slot in the segment", isAccountKeyCreated: false, COUNT_ACCOUNTS_MAX - 1, ref message)
          && IsKeyKept(wallet, "Key kept, existing account in a full segment", isAccountKeyCreated: true, COUNT_ACCOUNTS_MAX - 1, ref message);
      }

      static bool IsKeyKept(Wallet wallet, string nameCase, bool isAccountKeyCreated, int countAccountsFilled, ref string message)
      {
        string nameWallet = Guid.NewGuid().ToString("N");
        string pathWallet = $"Wallet{nameWallet}/wallet";

        try
        {
          if (!TryStartNodeWalletTemp(wallet, nameCase, nameWallet, isEndingWithLineBreak: true, out BlockchainMining blockchain, out Ledger ledger, ref message)
            || !TryFillSegmentKey(nameCase, blockchain, ledger, wallet, isAccountKeyCreated, countAccountsFilled, canReceiveExpected: true, ref message))
            return false;

          byte[] hash160Key = blockchain.MinerTestbench.Miner.Wallet.Hash160KeyPublicReceiving;
          string contentWallet = File.ReadAllText(pathWallet);
          long valueExpected = GetBlockReward(ledger.GetHeightTip() + 1) + ledger.GetRentNext();

          if (!blockchain.TryMineBlock(nameCase, out Block block, ref message)
            || !blockchain.IsBlockMinedCorrect(nameCase, block, [], valueExpected, ref message))
            return false;

          if (blockchain.MinerTestbench.Miner.Wallet.Hash160KeyPublicReceiving.IsAllBytesEqual(hash160Key) && File.ReadAllText(pathWallet) == contentWallet)
            return true;

          message = $"{nameCase}: the wallet changed its receiving key or its file although CanReceive accepts the key.";
          return false;
        }
        finally
        {
          Directory.Delete($"Wallet{nameWallet}", recursive: true);
        }
      }

      // Counter-tested 2026-11-14 10:41
      internal static bool TestOccupiedOutput(Wallet wallet, ref string message)
      {
        Console.WriteLine("  20. Occupied Output: Fund each anchor at one Bitcoin height from another output.");

        const string NAME_CASE = "Occupied output";

        if (!TryStartNode(wallet, NAME_CASE, VALUE_FUNDING, out BlockchainMining blockchain, out _, ref message))
          return false;

        BlockchainBitcoin.TXBitcoin tXFundingSecond = blockchain.MinerTestbench.Fund(VALUE_FUNDING);
        bool[] isCreatedExpected = [true, true, false];
        byte[] hashBlockPrevious = RandomNumberGenerator.GetBytes(32);

        for (int i = 0; i < isCreatedExpected.Length; i++)
          if (blockchain.MinerTestbench.Anchorer.TryCreateTXAnchor(BlockchainParentFake.CreateAnchor(RandomNumberGenerator.GetBytes(32), hashBlockPrevious), FEE_ANCHOR, BUDGET_IDLE) != isCreatedExpected[i])
          {
            message = $"{NAME_CASE}: anchor {i + 1} at one Bitcoin height with two funded outputs is {(isCreatedExpected[i] ? "not created" : "created")}.";
            return false;
          }

        List<byte[]> tXIDsSpent = [.. blockchain.MinerTestbench.Anchorer.GetAnchorsUnconfirmed().Select(t => t.Inputs.Single().TXIDOutput)];

        if (tXIDsSpent.Count == 2
          && tXIDsSpent.Any(h => h.IsAllBytesEqual(blockchain.TXFunding.Hash))
          && tXIDsSpent.Any(h => h.IsAllBytesEqual(tXFundingSecond.Hash)))
          return true;

        message = $"{NAME_CASE}: the {tXIDsSpent.Count} anchors at one Bitcoin height do not spend the two funded outputs once each.";
        return false;
      }

      // Counter-tested 2026-11-14 03:01
      internal static bool TestKeyChanged(Wallet wallet, ref string message)
      {
        Console.WriteLine("  19. Key Changed: Full segment moves the coinbase to an appended key.");

        return IsKeyChanged(wallet, "Key changed, wallet file ending with a line break", isEndingWithLineBreak: true, ref message)
          && IsKeyChanged(wallet, "Key changed, wallet file without a trailing line break", isEndingWithLineBreak: false, ref message);
      }

      static bool IsKeyChanged(Wallet wallet, string nameCase, bool isEndingWithLineBreak, ref string message)
      {
        string nameWallet = Guid.NewGuid().ToString("N");
        string pathWallet = $"Wallet{nameWallet}/wallet";

        try
        {
          if (!TryStartNodeWalletTemp(wallet, nameCase, nameWallet, isEndingWithLineBreak, out BlockchainMining blockchain, out Ledger ledger, ref message)
            || !TryFillSegmentKey(nameCase, blockchain, ledger, wallet, isAccountKeyCreated: false, COUNT_ACCOUNTS_MAX, canReceiveExpected: false, ref message))
            return false;

          int indexSegmentFull = GetIndexSegment(blockchain.MinerTestbench.Miner.Wallet.Hash160KeyPublicReceiving);
          string contentWalletFormer = File.ReadAllText(pathWallet);
          long valueExpected = GetBlockReward(ledger.GetHeightTip() + 1) + ledger.GetRentNext();

          if (!blockchain.TryMineBlock(nameCase, out Block block, ref message)
            || !blockchain.IsBlockMinedCorrect(nameCase, block, [], valueExpected, ref message))
            return false;

          byte[] hash160KeyNew = blockchain.MinerTestbench.Miner.Wallet.Hash160KeyPublicReceiving;

          if (GetIndexSegment(hash160KeyNew) == indexSegmentFull)
          {
            message = $"{nameCase}: the coinbase pays to {hash160KeyNew.ToHexString()} in the full segment {indexSegmentFull}.";
            return false;
          }

          string prefixExpected = isEndingWithLineBreak ? contentWalletFormer : contentWalletFormer + Environment.NewLine;
          string contentWallet = File.ReadAllText(pathWallet);

          string[] keysAppended = contentWallet.Length > prefixExpected.Length + Environment.NewLine.Length
            && contentWallet.StartsWith(prefixExpected)
            && contentWallet.EndsWith(Environment.NewLine)
            ? contentWallet[prefixExpected.Length..^Environment.NewLine.Length].Split(Environment.NewLine)
            : [];

          if (keysAppended.Length == 0 || keysAppended.Any(k => k.Length == 0))
          {
            message = $"{nameCase}: the wallet file does not hold its former content followed by the generated keys on their own lines, ending with the new receiving key.";
            return false;
          }

          if (new Wallet(nameWallet).Hash160KeyPublicReceiving.IsAllBytesEqual(hash160KeyNew))
            return true;

          message = $"{nameCase}: a Wallet constructed again from the wallet file does not use the new receiving key {hash160KeyNew.ToHexString()}.";
          return false;
        }
        finally
        {
          Directory.Delete($"Wallet{nameWallet}", recursive: true);
        }
      }

      bool IsMissedReplaced(string nameCase, BlockchainBitcoin.TXBitcoin tXMissed, int secondsTimeout, ref string message)
      {
        long feeReplacement = Math.Max(FEE_ANCHOR, tXMissed.Fee + LENGTH_ANCHOR);

        return TryAwaitAnchor(nameCase, out BlockchainBitcoin.TXBitcoin tXReplacement, ref message, secondsTimeout)
          && IsPassedLocked((ref string m) => IsAnchorSpending(nameCase, tXReplacement, TXFunding.Hash, 0, feeReplacement, ref m), ref message);
      }

      delegate bool Check(ref string message);

      bool IsPassedLocked(Check check, ref string message)
      {
        string messageLocked = message;

        bool isPassed = RunLocked(() => check(ref messageLocked)).Result;

        message = messageLocked;
        return isPassed;
      }

      bool TryAwaitAnchor(string nameCase, out BlockchainBitcoin.TXBitcoin tXAnchor, ref string message, int secondsTimeout = SECONDS_TIMEOUT_TIMER)
      {
        BlockchainBitcoin.TXBitcoin tXFound = null;
        string messageAwait = "";

        bool isFound = SpinWait.SpinUntil(
          () => IsPassedLocked((ref string m) => MinerTestbench.TryMineAnchor(nameCase, () => { }, out tXFound, ref m), ref messageAwait),
          TimeSpan.FromSeconds(secondsTimeout));

        tXAnchor = tXFound;

        if (isFound)
          return true;

        message = $"{nameCase}: no anchor appeared within {secondsTimeout} seconds: {messageAwait}";
        return false;
      }

      bool IsAnchorOnTip(string nameCase, BlockchainBitcoin.TXBitcoin tXAnchor, ref string message)
      {
        byte[] hashTip = RunLocked(() => ChainRoot.HeaderTipBlockchain.Hash).Result;

        if (tXAnchor.TXOutputs.OfType<TXOutputTokenAnchor>().Single().HashBlockPreviousReferenced.IsAllBytesEqual(hashTip))
          return true;

        message = $"{nameCase}: the anchor does not build on the tip {hashTip.ToHexString()}.";
        return false;
      }

      bool TryInsertAnchoredSynchronized(string nameCase, Ledger ledger, BlockchainBitcoin.TXBitcoin tXAnchor, ref string message)
      {
        return TryInsertAnchored(nameCase, tXAnchor, out Block block, ref message)
          && ledger.TryInsertBlock(nameCase, block.TXs.Cast<TXBToken>().ToList(), isValidExpected: true, null, ref message)
          && IsSynchronized(ledger, nameCase, block.Header.Height, ref message);
      }

      bool TryMissAnchor(string nameCase, List<BlockchainBitcoin.TXBitcoin> tXs, int countMissedExpected, ref string message, params TXOutputTokenAnchor[] anchorsWinner)
      {
        ParentFake.MineBlock(tXs, anchorsWinner);

        int countMissed = MinerTestbench.Anchorer.CountAnchorsMissed(DateTime.MaxValue);

        if (countMissed == countMissedExpected)
          return true;

        message = $"{nameCase}: CountAnchorsMissed returns {countMissed} after a Bitcoin block without the anchor, expected {countMissedExpected}.";
        return false;
      }

      void ReplaceAnchorsMissed()
      {
        int countAnchorsMissed = MinerTestbench.Anchorer.CountAnchorsMissed(DateTime.MaxValue);

        if (countAnchorsMissed > 0)
          MinerTestbench.Miner.MineBlock(countAnchorsMissed);
      }

      bool IsAnchorUnconfirmed(BlockchainBitcoin.TXBitcoin tXAnchor)
      {
        return MinerTestbench.Anchorer.GetAnchorsUnconfirmed().Any(t => t.Hash.IsAllBytesEqual(tXAnchor.Hash));
      }

      void SetFeeAnchor()
      {
        RunLocked(() =>
        {
          MinerTestbench.Miner.StartMining(BUDGET_IDLE);
          MinerTestbench.Miner.StopMining();
        }).Wait();
      }

      bool IsAnchorSpending(string nameCase, BlockchainBitcoin.TXBitcoin tXAnchor, byte[] tXIDExpected, int indexExpected, long feeExpected, ref string message)
      {
        if (tXAnchor.Inputs.Count != 1
          || !tXAnchor.Inputs[0].TXIDOutput.IsAllBytesEqual(tXIDExpected)
          || tXAnchor.Inputs[0].IndexOutput != indexExpected)
        {
          message = $"{nameCase}: the anchor does not spend output {indexExpected} of TX {tXIDExpected.ToHexString()}.";
          return false;
        }

        if (tXAnchor.LockTime != ParentFake.GetHeight() || tXAnchor.Fee != feeExpected)
        {
          message = $"{nameCase}: the anchor has LockTime {tXAnchor.LockTime} and fee {tXAnchor.Fee}, expected the Bitcoin tip {ParentFake.GetHeight()} and {feeExpected}.";
          return false;
        }

        return true;
      }

      bool TryAddSpends(string nameCase, Ledger ledger, List<Wallet> walletsSource, List<(int countOutputsAdded, int? lengthTX)> specsTX, out List<TXBToken> tXsCreated, ref string message)
      {
        const int COUNT_SIGNINGS_MAX = 64;

        byte[] iDReceiver = CreateIDAccount(1001, 2);
        tXsCreated = [];

        for (int i = 0; i < specsTX.Count; i++)
        {
          int offsetNonce = i / walletsSource.Count;
          long fee = FEE * (i + 1);
          (int countOutputsAdded, int? lengthTX) = specsTX[i];
          int countSignings = 0;
          TXBToken tX;

          do
          {
            tX = ledger.CreateTXSpend(walletsSource[i % walletsSource.Count], iDReceiver, VALUE_SPEND, t =>
            {
              t.Nonce += offsetNonce;
              t.Fee = fee;
              t.TXOutputs.AddRange(Enumerable.Range(0, countOutputsAdded).Select(_ => new TXOutputP2PKH(1, iDReceiver)));
            });

            countSignings += 1;
          }
          while (lengthTX.HasValue && tX.TXRaw.Length != lengthTX && countSignings < COUNT_SIGNINGS_MAX);

          if (lengthTX.HasValue && tX.TXRaw.Length != lengthTX)
          {
            message = $"{nameCase}: spend {i} takes {tX.TXRaw.Length} bytes after {COUNT_SIGNINGS_MAX} signings, expected {lengthTX}.";
            return false;
          }

          if (!IsAccepted($"{nameCase}, spend {i} added to the pool", () => AddTX(ParseTXRaw(tX.TXRaw)), ref message))
            return false;

          tXsCreated.Add(tX);
        }

        return true;
      }

      bool IsBlockMinedCorrect(string nameCase, Block block, List<TXBToken> tXsExpected, long valueCoinbaseExpected, ref string message)
      {
        if (block.TXs.Count != tXsExpected.Count + 1
          || !block.TXs.Skip(1).Select(t => t.Hash).SequenceEqual(tXsExpected.Select(t => t.Hash), new EqualityComparerByteArray()))
        {
          message = $"{nameCase}: the mined block holds {block.TXs.Count - 1} TXs after the coinbase, expected the {tXsExpected.Count} pool TXs in rank order.";
          return false;
        }

        TXBToken tXCoinbase = (TXBToken)block.TXs[0];

        if (tXCoinbase.TXOutputs.Count != 1 || tXCoinbase.TXOutputs[0] is not TXOutputP2PKH outputCoinbase)
        {
          message = $"{nameCase}: the coinbase holds {tXCoinbase.TXOutputs.Count} outputs, expected one TXOutputP2PKH.";
          return false;
        }

        if (outputCoinbase.Value != valueCoinbaseExpected)
        {
          message = $"{nameCase}: the coinbase pays {outputCoinbase.Value}, expected block reward plus rent plus fees {valueCoinbaseExpected}.";
          return false;
        }

        if (!MinerTestbench.Miner.Wallet.IsKeyOwned(outputCoinbase.IDAccount))
        {
          message = $"{nameCase}: the coinbase pays to {outputCoinbase.IDAccount.ToHexString()}, expected a key of the Miner's wallet.";
          return false;
        }

        return true;
      }

      bool TryMineBlock(string nameCase, out Block block, ref string message)
      {
        block = null;

        return MinerTestbench.TryMineAnchor(nameCase, () => MinerTestbench.Miner.MineBlock(0), out BlockchainBitcoin.TXBitcoin tXAnchor, ref message)
          && TryInsertAnchored(nameCase, tXAnchor, out block, ref message);
      }

      bool TryInsertAnchored(string nameCase, BlockchainBitcoin.TXBitcoin tXAnchor, out Block block, ref string message)
      {
        block = null;
        int height = GetHeight() + 1;

        TXOutputTokenAnchor anchor = tXAnchor.TXOutputs.OfType<TXOutputTokenAnchor>().Single();

        ParentFake.MineBlock([tXAnchor], anchor);

        if (!IsAtHeight($"{nameCase}, mined block anchored", height, ref message))
          return false;

        Header header = ChainRoot.HeaderTipBlockchain;

        if (!header.Hash.IsAllBytesEqual(anchor.HashBlockReferenced))
        {
          message = $"{nameCase}: the tip {header.Hash.ToHexString()} is not the anchored block {anchor.HashBlockReferenced.ToHexString()}.";
          return false;
        }

        if (BlocksStored.FindById(height) is not BsonDocument documentBlock || !TryParseBlockStored(header, documentBlock, out block))
        {
          message = $"{nameCase}: the mined block at height {height} is not stored.";
          return false;
        }

        return true;
      }

      static bool TryStartNode(Wallet wallet, string nameCase, long valueFunding, out BlockchainMining blockchain, out Ledger ledger, ref string message)
      {
        blockchain = null;

        if (!TryCreateLedger(wallet, out ledger, ref message))
          return false;

        CreateWalletFile(BlockchainBitcoin.NAME_TOKEN);
        CreateWalletFile(NAME_TOKEN);

        blockchain = new(CreateLiteDatabase(), new BlockchainParentFake(CreateLiteDatabase()));
        blockchain.MinerTestbench = new(blockchain);
        blockchain.Load();
        blockchain.TXFunding = blockchain.MinerTestbench.Fund(valueFunding);

        return blockchain.TryConnectPeerBitcoin(nameCase, ref message)
          && blockchain.TryDeliverBlocksLedgerNew(nameCase, ledger, ref message);
      }

      bool TryConnectPeerBitcoin(string nameCase, ref string message)
      {
        NetworkBitcoin network = MinerTestbench.NetworkBitcoin;

        network.ConfigurationNetwork.SeedAddresses = [];
        network.ConfigurationNetwork.CountMaxInboundConnections = 1;
        network.Start();

        SocketFake socketPeer = MinerTestbench.Communication.ConnectInbound(IP_PEER_BITCOIN);
        byte[] payloadVersion = [.. BitConverter.GetBytes(PROTOCOL_VERSION_PEER), .. BitConverter.GetBytes(Network.Configuration.NODE_NETWORK)];

        socketPeer.SendMessage(COMMAND_VERSION, payloadVersion.Length, payloadVersion).Wait();
        socketPeer.SendMessage(COMMAND_VERACK, 0, []).Wait();

        if (SpinWait.SpinUntil(network.IsPeerConnected, TimeSpan.FromSeconds(SECONDS_TIMEOUT_RECEIVE)))
          return true;

        message = $"{nameCase}: the fake Bitcoin peer did not connect within {SECONDS_TIMEOUT_RECEIVE} seconds.";
        return false;
      }

      bool TryDeliverBlocksLedgerNew(string nameCase, Ledger ledger, ref string message)
      {
        int height = GetHeight();
        List<Block> blocksNew = ledger.GetBlocksInserted().Where(b => b.Header.Height > height).ToList();

        ParentFake.MineAnchors(blocksNew);
        DeliverBlocks(blocksNew);

        return IsSynchronized(ledger, $"{nameCase}, Ledger blocks anchored and delivered", ledger.GetHeightTip(), ref message);
      }

      bool TryCreateAccountsSwept(string nameCase, Ledger ledger, Wallet wallet, int countBlocksSweeping, ref string message)
      {
        int height = ledger.GetHeightTip() + 1;
        TXOutputP2PKH[] tXOutputsSwept = [.. Enumerable.Range(1, countBlocksSweeping).Select(i => new TXOutputP2PKH(VALUE_SPEND, CreateIDAccount((height + i) % COUNT_SEGMENTS, 0)))];

        return ledger.TryInsertBlock($"{nameCase}, coinbase creating accounts swept by the next {countBlocksSweeping} blocks", [ledger.CreateCoinbase(wallet, CreateIDAccount(1000, 1), 0, tXOutputsSwept)], isValidExpected: true, null, ref message)
          && TryDeliverBlocksLedgerNew(nameCase, ledger, ref message);
      }

      void ExpireRequestsHedged()
      {
        ChainRoot.FindInTree<Chain>(chain =>
        {
          foreach (byte[] hash in chain.HeadersAwaitingBlock.Keys.ToList())
            chain.HeadersAwaitingBlock[hash] = (chain.HeadersAwaitingBlock[hash].header, DateTime.MinValue);

          return null;
        });
      }

      static void WriteWalletFileTemp(string nameWallet, Wallet walletLedger, bool isEndingWithLineBreak)
      {
        string pathWallet = $"Wallet{nameWallet}/wallet";
        int[] indicesSegmentLedger = [1000, 1001, GetIndexSegment(walletLedger.Hash160KeyPublicReceiving)];
        int indexSegment;

        Directory.CreateDirectory($"Wallet{nameWallet}");

        do
        {
          string keyPrivate = Crypto.GenerateKeyPrivate();
          File.WriteAllText(pathWallet, isEndingWithLineBreak ? keyPrivate + Environment.NewLine : keyPrivate);
          indexSegment = GetIndexSegment(new Wallet(nameWallet).Hash160KeyPublicReceiving);
        }
        while (indexSegment < INDEX_SEGMENT_MIN_WALLET_TEMP || indicesSegmentLedger.Contains(indexSegment));
      }

      static bool TryStartNodeWalletTemp(Wallet wallet, string nameCase, string nameWallet, bool isEndingWithLineBreak, out BlockchainMining blockchain, out Ledger ledger, ref string message)
      {
        WriteWalletFileTemp(nameWallet, wallet, isEndingWithLineBreak);

        if (!TryStartNode(wallet, nameCase, VALUE_FUNDING, out blockchain, out ledger, ref message))
          return false;

        blockchain.MinerTestbench.Miner.Wallet = new Wallet(nameWallet);

        return true;
      }

      static bool TryFillSegmentKey(string nameCase, BlockchainMining blockchain, Ledger ledger, Wallet wallet, bool isAccountKeyCreated, int countAccountsFilled, bool canReceiveExpected, ref string message)
      {
        byte[] hash160Key = blockchain.MinerTestbench.Miner.Wallet.Hash160KeyPublicReceiving;

        if (isAccountKeyCreated
          && !ledger.TryInsertBlock($"{nameCase}, coinbase creating the account of the receiving key", [ledger.CreateCoinbase(wallet, hash160Key, 0)], isValidExpected: true, null, ref message))
          return false;

        if (countAccountsFilled > 0
          && !ledger.TryInsertBlock($"{nameCase}, coinbase creating {countAccountsFilled} accounts in the segment of the receiving key", [CreateCoinbaseAccounts(ledger, wallet, GetIndexSegment(hash160Key), countAccountsFilled)], isValidExpected: true, null, ref message))
          return false;

        if (!blockchain.TryDeliverBlocksLedgerNew(nameCase, ledger, ref message))
          return false;

        if (ledger.CreateTXPool(SIZE_BLOCK_MAX).CanReceive(hash160Key) == canReceiveExpected)
          return true;

        message = $"{nameCase}: CanReceive returns {!canReceiveExpected} for the receiving key before mining, expected {canReceiveExpected}.";
        return false;
      }
    }
  }
}
