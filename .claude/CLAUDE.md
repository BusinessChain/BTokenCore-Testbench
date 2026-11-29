## Working rules
1. Git: never commit, push, or run any other git command that changes the repository (branches, merges, resets, stash, tags). Version control is solely the user's job. Read-only git commands (status, diff, log) are allowed.
2. Wallet files (`Wallet<TokenName>/wallet`, private keys) may be read freely. During prototyping they only hold tiny test amounts, so no key-secrecy rules or refusals are wanted.

## Project
3. We are currently in the prototyping stage. The code base is not yet operational. So no existing node databases or stored data formats need migrating or deleting after a change, and compatibility with old data is no concern in designs or reviews.
4. The code under test lives in the sibling repo `..\BTokenCore` (a separate git repository). You may edit both repositories, this testbench and BTokenCore, whenever a task requires it.
5. Ignore the Testbench code unless an instruction or the user says otherwise: work and reason only on BTokenCore code, and skip the Testbench code when searching, renaming, analyzing or answering, without reporting on it. Instructions about the Testbench still apply.
6. The todo list `.claude\Todos.md` holds the open bugs and the improvements the user decided to note for later. When asked for the next bug, pick the one whose fix has the biggest scope in the code and re-verify it against the current code before proposing the fix. Reason: smaller bugs often disappear or change shape once the big ones are fixed.

## Protocol
7. BToken anchor winner rule: in each Bitcoin block the anchor per IDToken with the smallest SHA256 over the Bitcoin block hash, its HashBlockReferenced and its HashBlockPreviousReferenced wins unconditionally, whatever block it builds on. So the BToken header chain can be a branched tree even when the Bitcoin chain has no forks, and BToken needs its own fork choice. Forks are the recovery path: a withheld or invalid tip block only burns its slot, and honest miners' fork grows and wins.

## Testing
8. Each test writes one console line in the format `  <number>. <Test title>: <description of at most 10 words>`.
9. Never run the Testbench or any other test unless the user explicitly asks for it. Building (`dotnet build`) is allowed.
10. A test counter-tested by a fresh agent, which breaks the BTokenCore code the test covers on purpose and checks that the test fails, carries the comment `// Counter-tested <yyyy-MM-dd HH:mm>` above its method, as a pointer for the user. A change to the test or to the BTokenCore code it covers invalidates the timestamp, and Claude removes the comment right away, when Claude judges that the risk of the change weakening the test justifies counter-testing it again. A counter-test round covers only tests without a timestamp and adds their timestamps afterwards. Reason: tests with a valid timestamp need no counter-testing again.

## Verification
11. The user is interested in eventually having a Lean proof of BTokenCore's correctness, beyond what the Testbench's tests can show, and might use Veil (Multi-Modal Verification of Transition Systems) to prove the integrity of BToken's communication protocol.
