import Lake
open Lake DSL
open System (FilePath)

package BTokenModel

target nativeO pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "Native.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "Native.c"
  buildLeanO oFile srcJob

@[default_target]
lean_lib BTokenModel where
  globs := #[.submodules `BTokenModel]
  defaultFacets := #[LeanLib.sharedFacet]
  moreLinkObjs := #[nativeO]
