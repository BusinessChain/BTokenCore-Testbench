import BTokenModel.ForkChoice

namespace BTokenModel

namespace NodeForkChoice

variable {β σ : Type}

theorem bytesEqual_eq (a b : ByteArray) : bytesEqual a b = decide (a = b) := by
  cases a with | mk d1 => cases b with | mk d2 =>
  by_cases h : d1 = d2 <;> simp [bytesEqual, h]

theorem eq_of_hash_eq : ∀ {L : List HeaderAnchored} {x y : HeaderAnchored},
    (L.map HeaderAnchored.hash).Nodup → x ∈ L → y ∈ L → x.hash = y.hash → x = y
  | [], _, _, _, hx, _, _ => by simp at hx
  | a :: L, x, y, hu, hx, hy, h => by
    rw [List.map_cons, List.nodup_cons] at hu
    simp only [List.mem_cons] at hx hy
    rcases hx with rfl | hx <;> rcases hy with rfl | hy
    · rfl
    · exact absurd (List.mem_map.mpr ⟨y, hy, h.symm⟩) hu.1
    · exact absurd (List.mem_map.mpr ⟨x, hx, h⟩) hu.1
    · exact eq_of_hash_eq hu.2 hx hy h

theorem findHeader_some {n : NodeForkChoice β σ} {hash : ByteArray} {h : HeaderAnchored}
    (hf : n.findHeader hash = some h) : h ∈ n.headers ∧ h.hash = hash := by
  refine ⟨List.mem_of_find?_eq_some hf, ?_⟩
  have := List.find?_some hf
  simpa [bytesEqual_eq] using this

theorem findHeader_of_mem {n : NodeForkChoice β σ} {h : HeaderAnchored}
    (hu : (n.headers.map HeaderAnchored.hash).Nodup) (hh : h ∈ n.headers) : n.findHeader h.hash = some h := by
  cases hf : n.findHeader h.hash with
  | none =>
    unfold findHeader at hf
    rw [List.find?_eq_none] at hf
    exact absurd (by simp [bytesEqual_eq]) (hf h hh)
  | some y =>
    have ⟨hy, hyh⟩ := findHeader_some hf
    rw [eq_of_hash_eq hu hy hh hyh]

theorem findHeader_none {n : NodeForkChoice β σ} {hash : ByteArray}
    (hf : n.findHeader hash = none) : ∀ h ∈ n.headers, h.hash ≠ hash := by
  unfold findHeader at hf
  rw [List.find?_eq_none] at hf
  intro h hh he
  exact hf h hh (by simp [bytesEqual_eq, he])

theorem findPrevious_some {n : NodeForkChoice β σ} {h p : HeaderAnchored}
    (hf : n.findPrevious h = some p) : p ∈ n.headers ∧ h.hashPrevious = some p.hash := by
  unfold findPrevious at hf
  cases hp : h.hashPrevious with
  | none => simp [hp] at hf
  | some x =>
    rw [hp] at hf
    have hf' : n.findHeader x = some p := by simpa using hf
    have ⟨hm, he⟩ := findHeader_some hf'
    exact ⟨hm, by rw [he]⟩

theorem findPrevious_of_mem {n : NodeForkChoice β σ} {h p : HeaderAnchored}
    (hu : (n.headers.map HeaderAnchored.hash).Nodup) (hp : p ∈ n.headers) (he : h.hashPrevious = some p.hash) :
    n.findPrevious h = some p := by
  unfold findPrevious
  rw [he]
  exact findHeader_of_mem hu hp

def lineage (n : NodeForkChoice β σ) (header : HeaderAnchored) : List HeaderAnchored :=
  match n.findPrevious header with
  | some previous => if _hlt : previous.height < header.height then lineage n previous ++ [header] else [header]
  | none => [header]
termination_by header.height

theorem lineage_cases (n : NodeForkChoice β σ) (x : HeaderAnchored) :
    n.lineage x = [x] ∨ ∃ p, n.findPrevious x = some p ∧ p.height < x.height ∧ n.lineage x = n.lineage p ++ [x] := by
  rw [lineage]
  split
  · rename_i p hp
    split
    · exact Or.inr ⟨p, hp, by assumption, rfl⟩
    · exact Or.inl rfl
  · exact Or.inl rfl

theorem lineage_some {n : NodeForkChoice β σ} {x p : HeaderAnchored} (hp : n.findPrevious x = some p)
    (hlt : p.height < x.height) : n.lineage x = n.lineage p ++ [x] := by
  rw [lineage]
  simp [hp, hlt]

theorem lineage_none {n : NodeForkChoice β σ} {x : HeaderAnchored} (hp : n.findPrevious x = none) :
    n.lineage x = [x] := by
  rw [lineage]
  simp [hp]

theorem lineage_induct (n : NodeForkChoice β σ) (P : HeaderAnchored → Prop)
    (base : ∀ x, n.lineage x = [x] → P x)
    (step : ∀ x p, n.findPrevious x = some p → p.height < x.height → n.lineage x = n.lineage p ++ [x] → P p → P x) :
    ∀ x, P x := by
  intro x
  rcases lineage_cases n x with h | ⟨p, hp, hlt, h⟩
  · exact base x h
  · exact step x p hp hlt h (lineage_induct n P base step p)
termination_by x => x.height

theorem lineage_last (n : NodeForkChoice β σ) (x : HeaderAnchored) : ∃ A, n.lineage x = A ++ [x] := by
  rcases lineage_cases n x with h | ⟨p, _, _, h⟩
  · exact ⟨[], h⟩
  · exact ⟨_, h⟩

theorem mem_lineage_self (n : NodeForkChoice β σ) (x : HeaderAnchored) : x ∈ n.lineage x := by
  have ⟨A, h⟩ := lineage_last n x
  rw [h]; simp

theorem lineage_sub (n : NodeForkChoice β σ) : ∀ x, x ∈ n.headers → ∀ y ∈ n.lineage x, y ∈ n.headers := by
  apply lineage_induct n
  · intro x h hx y hy
    rw [h] at hy
    simp at hy
    rw [hy]; exact hx
  · intro x p hp _ h ih hx y hy
    rw [h] at hy
    rcases List.mem_append.mp hy with hy | hy
    · exact ih (findPrevious_some hp).1 y hy
    · simp at hy; rw [hy]; exact hx

theorem lineage_height (n : NodeForkChoice β σ) : ∀ x, ∀ y ∈ n.lineage x, y.height ≤ x.height ∧ (y ≠ x → y.height < x.height) := by
  apply lineage_induct n
  · intro x h y hy
    rw [h] at hy
    simp at hy
    subst hy
    exact ⟨Nat.le_refl _, fun h => absurd rfl h⟩
  · intro x p _ hlt h ih y hy
    rw [h] at hy
    rcases List.mem_append.mp hy with hy | hy
    · have := (ih y hy).1
      exact ⟨by omega, fun _ => by omega⟩
    · simp at hy
      subst hy
      exact ⟨Nat.le_refl _, fun h => absurd rfl h⟩

theorem lineage_nodup (n : NodeForkChoice β σ) : ∀ x, (n.lineage x).Nodup := by
  apply lineage_induct n
  · intro x h
    rw [h]; simp
  · intro x p _ hlt h ih
    rw [h, List.nodup_append]
    refine ⟨ih, by simp, ?_⟩
    intro a ha b hb
    simp at hb
    subst hb
    have := (lineage_height n p a ha).1
    intro he; subst he; omega

theorem lineage_prefix (n : NodeForkChoice β σ) : ∀ x A y B, n.lineage x = A ++ y :: B → n.lineage y = A ++ [y] := by
  apply lineage_induct n
  · intro x h A y B hl
    rw [h] at hl
    cases A with
    | nil =>
      simp at hl
      obtain ⟨rfl, rfl⟩ := hl
      rw [h]; rfl
    | cons a A =>
      simp at hl
  · intro x p _ _ h ih A y B hl
    rw [h] at hl
    rcases List.eq_nil_or_concat B with rfl | ⟨B, c, rfl⟩
    · have := List.append_inj' hl rfl
      simp at this
      obtain ⟨h1, rfl⟩ := this
      rw [h, h1]
    · have : n.lineage p ++ [x] = (A ++ y :: B) ++ [c] := by rw [hl]; simp
      have := List.append_inj' this rfl
      exact ih A y B this.1

structure Tree (headerRoot : HeaderAnchored) (n : NodeForkChoice β σ) : Prop where
  unique : (n.headers.map HeaderAnchored.hash).Nodup
  rootOnly : ∀ h ∈ n.headers, h.hashPrevious = none → h = headerRoot
  linked : ∀ h ∈ n.headers, ∀ hash, h.hashPrevious = some hash → ∃ p ∈ n.headers, p.hash = hash ∧ p.height + 1 = h.height
  aboveRoot : ∀ h ∈ n.headers, headerRoot.height ≤ h.height

theorem Tree.previous {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) {x p : HeaderAnchored}
    (hx : x ∈ n.headers) (hp : n.findPrevious x = some p) : p.height + 1 = x.height := by
  have ⟨hpm, he⟩ := findPrevious_some hp
  have ⟨q, hq, hqh, hqe⟩ := ht.linked x hx p.hash he
  rw [← eq_of_hash_eq ht.unique hq hpm hqh]
  exact hqe

theorem Tree.parent {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) {x : HeaderAnchored}
    (hx : x ∈ n.headers) (hr : x ≠ r) :
    ∃ p, p ∈ n.headers ∧ n.findPrevious x = some p ∧ p.height + 1 = x.height ∧ n.lineage x = n.lineage p ++ [x] := by
  cases hh : x.hashPrevious with
  | none => exact absurd (ht.rootOnly x hx hh) hr
  | some hash =>
    have ⟨p, hp, hph, hpe⟩ := ht.linked x hx hash hh
    have hf : n.findPrevious x = some p := findPrevious_of_mem ht.unique hp (by rw [hh, hph])
    exact ⟨p, hp, hf, hpe, lineage_some hf (by omega)⟩

theorem walk_eq {n : NodeForkChoice β σ} (hfall : ∀ x ∈ n.headers, ∀ p, n.findPrevious x = some p → p.height < x.height) :
    ∀ fuel x acc, x ∈ n.headers → (n.lineage x).length ≤ fuel → getAncestors.walk n fuel x acc = n.lineage x ++ acc
  | 0, x, acc, _, hl => by
    have := List.length_pos_of_mem (mem_lineage_self n x)
    omega
  | fuel + 1, x, acc, hx, hl => by
    cases hp : n.findPrevious x with
    | none =>
      simp only [getAncestors.walk, hp]
      rw [lineage_none hp]; simp
    | some p =>
      simp only [getAncestors.walk, hp]
      have hlt := hfall x hx p hp
      rw [lineage_some hp hlt] at hl ⊢
      simp at hl
      rw [walk_eq hfall fuel p (x :: acc) (findPrevious_some hp).1 (by omega)]
      simp

theorem getAncestors_eq {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) {x : HeaderAnchored}
    (hx : x ∈ n.headers) : n.getAncestors x = n.lineage x := by
  unfold getAncestors
  have hlen := List.Nodup.length_le_of_subset (lineage_nodup n x) (fun y hy => lineage_sub n x hx y hy)
  rw [walk_eq (fun y hy p hp => by have := ht.previous hy hp; omega) _ x [] hx (by omega)]
  simp

theorem isAncestorOfTip_iff {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) (htip : n.tip ∈ n.headers)
    (h : HeaderAnchored) : n.isAncestorOfTip h = true ↔ ∃ a ∈ n.lineage n.tip, a.hash = h.hash := by
  unfold isAncestorOfTip
  rw [getAncestors_eq ht htip]
  simp [bytesEqual_eq]

theorem getPathFromBase_of_lineage {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) {x : HeaderAnchored}
    (hx : x ∈ n.headers) {A B : List HeaderAnchored} (hl : n.lineage x = A ++ n.base :: B) :
    n.getPathFromBase x = some B := by
  unfold getPathFromBase
  rw [getAncestors_eq ht hx, hl]
  have hnd := lineage_nodup n x
  rw [hl, List.nodup_append] at hnd
  have hsub := lineage_sub n x hx
  rw [hl] at hsub
  have hbase : n.base ∈ n.headers := hsub n.base (by simp)
  rw [List.dropWhile_append_of_pos]
  · simp [bytesEqual_eq]
  · intro a ha
    have hne : a.hash ≠ n.base.hash := by
      intro he
      have := eq_of_hash_eq ht.unique (hsub a (by simp [ha])) hbase he
      subst this
      exact hnd.2.2 _ ha _ (by simp) rfl
    simp [bytesEqual_eq, hne]

theorem dropWhile_eq_cons {α : Type} (p : α → Bool) : ∀ (l : List α) (y : α) (B : List α),
    l.dropWhile p = y :: B → ∃ A, l = A ++ y :: B ∧ p y = false
  | [], _, _, h => by simp at h
  | a :: l, y, B, h => by
    by_cases hp : p a
    · rw [List.dropWhile_cons_of_pos hp] at h
      have ⟨A, hA, hy⟩ := dropWhile_eq_cons p l y B h
      exact ⟨a :: A, by rw [hA]; rfl, hy⟩
    · rw [List.dropWhile_cons_of_neg hp] at h
      simp at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨[], rfl, by simpa using hp⟩

theorem lineage_of_getPathFromBase {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) {x : HeaderAnchored}
    (hx : x ∈ n.headers) (hbase : n.base ∈ n.headers) {B : List HeaderAnchored} (hp : n.getPathFromBase x = some B) :
    ∃ A, n.lineage x = A ++ n.base :: B := by
  unfold getPathFromBase at hp
  rw [getAncestors_eq ht hx] at hp
  split at hp
  · rename_i y path heq
    simp at hp
    subst hp
    have ⟨A, hA, hy⟩ := dropWhile_eq_cons _ _ y _ heq
    have hym : y ∈ n.headers := lineage_sub n x hx y (by rw [hA]; simp)
    simp [bytesEqual_eq] at hy
    rw [eq_of_hash_eq ht.unique hym hbase hy] at hA
    exact ⟨A, hA⟩
  · simp at hp

inductive Desc (L : List HeaderAnchored) (hash : ByteArray) : HeaderAnchored → Prop
  | self {x : HeaderAnchored} : x.hash = hash → Desc L hash x
  | child {x p : HeaderAnchored} : Desc L hash p → p ∈ L → x.hashPrevious = some p.hash → Desc L hash x

theorem desc_lineage {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) {hash : ByteArray} {x : HeaderAnchored}
    (hd : Desc n.headers hash x) (hx : x ∈ n.headers) : ∃ y ∈ n.lineage x, y.hash = hash := by
  induction hd with
  | self he => exact ⟨_, mem_lineage_self n _, he⟩
  | @child x p _ hp he ih =>
    have hf : n.findPrevious x = some p := findPrevious_of_mem ht.unique hp he
    have hh := ht.previous hx hf
    have ⟨y, hy, hyh⟩ := ih hp
    rw [lineage_some hf (by omega)]
    exact ⟨y, by simp [hy], hyh⟩

def Removed (hashes : List ByteArray) (c : HeaderAnchored) : Prop :=
  c.hash ∈ hashes ∨ ∃ z ∈ hashes, c.hashPrevious = some z

theorem isRemoved_iff (hashes : List ByteArray) (c : HeaderAnchored) :
    (hashes.any fun (hash : ByteArray) => bytesEqual hash c.hash || c.hashPrevious.any (bytesEqual hash)) = true ↔
      Removed hashes c := by
  unfold Removed
  cases hc : c.hashPrevious with
  | none =>
    simp only [List.any_eq_true, Option.any_none, Bool.or_false, bytesEqual_eq, decide_eq_true_eq]
    constructor
    · rintro ⟨z, hz, h⟩
      exact Or.inl (h ▸ hz)
    · rintro (h | ⟨z, _, h⟩)
      · exact ⟨_, h, rfl⟩
      · exact absurd h (by simp)
  | some b =>
    simp only [List.any_eq_true, Bool.or_eq_true, Option.any_some, bytesEqual_eq, decide_eq_true_eq, Option.some.injEq]
    constructor
    · rintro ⟨z, hz, h | h⟩
      · exact Or.inl (h ▸ hz)
      · exact Or.inr ⟨z, hz, h.symm⟩
    · rintro (h | ⟨z, hz, h⟩)
      · exact ⟨c.hash, h, Or.inl rfl⟩
      · exact ⟨z, hz, Or.inr h.symm⟩

def Marked (L : List HeaderAnchored) (hash : ByteArray) (z : ByteArray) : Prop :=
  z = hash ∨ ∃ y ∈ L, y.hash = z ∧ Desc L hash y

theorem desc_of_removed {L : List HeaderAnchored} {hash : ByteArray}
    (hu : (L.map HeaderAnchored.hash).Nodup)
    (hl : ∀ h ∈ L, ∀ z, h.hashPrevious = some z → ∃ p ∈ L, p.hash = z)
    {hashes : List ByteArray} (hm : ∀ z ∈ hashes, Marked L hash z) {x : HeaderAnchored} (hx : x ∈ L)
    (hr : Removed hashes x) : Desc L hash x := by
  rcases hr with hr | ⟨z, hz, he⟩
  · rcases hm _ hr with h | ⟨y, hy, hyh, hyd⟩
    · exact Desc.self h
    · rw [eq_of_hash_eq hu hx hy hyh.symm]; exact hyd
  · have ⟨p, hp, hph⟩ := hl x hx z he
    have hpd : Desc L hash p := by
      rcases hm z hz with h | ⟨y, hy, hyh, hyd⟩
      · exact Desc.self (hph.trans h)
      · rw [eq_of_hash_eq hu hp hy (hph.trans hyh.symm)]; exact hyd
    exact Desc.child hpd hp (by rw [he, hph])

structure Collecting (L : List HeaderAnchored) (hash : ByteArray) (hashes : List ByteArray) (cur : List HeaderAnchored) : Prop where
  sub : cur.Sublist L
  marked : ∀ z ∈ hashes, Marked L hash z
  recorded : ∀ x ∈ L, x ∉ cur → x.hash ∈ hashes
  desc : ∀ x ∈ L, x ∉ cur → Desc L hash x
  target : hash ∈ hashes

def isRemovedFn (hashes : List ByteArray) (candidate : HeaderAnchored) : Bool :=
  hashes.any fun (hash : ByteArray) => bytesEqual hash candidate.hash || candidate.hashPrevious.any (bytesEqual hash)

theorem collect_succ (fuel : Nat) (hashes : List ByteArray) (cur : List HeaderAnchored) :
    cutOff.collect (fuel + 1) hashes cur =
      if cur.any (isRemovedFn hashes) then
        cutOff.collect fuel (hashes ++ (cur.filter (isRemovedFn hashes)).map HeaderAnchored.hash)
          (cur.filter fun (c : HeaderAnchored) => !isRemovedFn hashes c)
      else cur := rfl

theorem collect_spec {L : List HeaderAnchored} {hash : ByteArray}
    (hu : (L.map HeaderAnchored.hash).Nodup)
    (hl : ∀ h ∈ L, ∀ z, h.hashPrevious = some z → ∃ p ∈ L, p.hash = z) :
    ∀ fuel hashes cur, cur.length ≤ fuel → Collecting L hash hashes cur →
      ∃ hashes', Collecting L hash hashes' (cutOff.collect fuel hashes cur) ∧
        ∀ x ∈ cutOff.collect fuel hashes cur, ¬ Removed hashes' x
  | 0, hashes, cur, hlen, hc => by
    have : cur = [] := List.eq_nil_of_length_eq_zero (by omega)
    subst this
    exact ⟨hashes, by simpa [cutOff.collect] using hc, by simp [cutOff.collect]⟩
  | fuel + 1, hashes, cur, hlen, hc => by
    rw [collect_succ]
    have hiff : ∀ c, isRemovedFn hashes c = true ↔ Removed hashes c := fun c => isRemoved_iff hashes c
    split
    · rename_i hany
      have ⟨w, hw, hwr⟩ := List.any_eq_true.mp hany
      have hsub : (cur.filter fun c => !isRemovedFn hashes c).Sublist cur := List.filter_sublist
      have hlt : (cur.filter fun c => !isRemovedFn hashes c).length < cur.length := by
        rcases Nat.lt_or_ge (cur.filter fun c => !isRemovedFn hashes c).length cur.length with h | h
        · exact h
        · have := hsub.eq_of_length (Nat.le_antisymm hsub.length_le h)
          have hw' : w ∈ cur.filter fun c => !isRemovedFn hashes c := by rw [this]; exact hw
          simp [hwr] at hw'
      apply collect_spec hu hl fuel _ _ (by omega)
      have hdesc : ∀ x ∈ cur, isRemovedFn hashes x = true → Desc L hash x := fun x hx hr =>
        desc_of_removed hu hl hc.marked (hc.sub.subset hx) ((hiff x).mp hr)
      have hrem : ∀ x ∈ cur, x ∉ cur.filter (fun c => !isRemovedFn hashes c) → isRemovedFn hashes x = true := by
        intro x hxc hn
        cases h : isRemovedFn hashes x
        · exact absurd (List.mem_filter.mpr ⟨hxc, by simp [h]⟩) hn
        · rfl
      refine ⟨hsub.trans hc.sub, ?_, ?_, ?_, by simp [hc.target]⟩
      · intro z hz
        rcases List.mem_append.mp hz with hz | hz
        · exact hc.marked z hz
        · simp only [List.mem_map, List.mem_filter] at hz
          obtain ⟨x, ⟨hx, hxr⟩, rfl⟩ := hz
          exact Or.inr ⟨x, hc.sub.subset hx, rfl, hdesc x hx hxr⟩
      · intro x hx hn
        by_cases hxc : x ∈ cur
        · exact List.mem_append_right _ (List.mem_map.mpr ⟨x, List.mem_filter.mpr ⟨hxc, hrem x hxc hn⟩, rfl⟩)
        · exact List.mem_append_left _ (hc.recorded x hx hxc)
      · intro x hx hn
        by_cases hxc : x ∈ cur
        · exact hdesc x hxc (hrem x hxc hn)
        · exact hc.desc x hx hxc
    · rename_i hany
      refine ⟨hashes, hc, fun x hx hr => hany ?_⟩
      exact List.any_eq_true.mpr ⟨x, hx, (hiff x).mpr hr⟩

theorem cutOff_spec {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) (H : HeaderAnchored) :
    (n.cutOff H).headers.Sublist n.headers ∧
    (∀ x ∈ n.headers, ¬ Desc n.headers H.hash x → x ∈ (n.cutOff H).headers) ∧
    (∀ x ∈ (n.cutOff H).headers, ∀ p ∈ n.headers, x.hashPrevious = some p.hash → p ∈ (n.cutOff H).headers) ∧
    (∀ x ∈ (n.cutOff H).headers, x.hash ≠ H.hash) := by
  have hl : ∀ h ∈ n.headers, ∀ z, h.hashPrevious = some z → ∃ p ∈ n.headers, p.hash = z := fun h hh z hz =>
    let ⟨p, hp, hph, _⟩ := ht.linked h hh z hz
    ⟨p, hp, hph⟩
  have ⟨hs, hc, hn⟩ := collect_spec (hash := H.hash) ht.unique hl n.headers.length [H.hash] n.headers (Nat.le_refl _)
    ⟨List.Sublist.refl _, by simp [Marked], fun _ hx hn => absurd hx hn, fun _ hx hn => absurd hx hn, by simp⟩
  have he : (n.cutOff H).headers = cutOff.collect n.headers.length [H.hash] n.headers := rfl
  rw [he]
  refine ⟨hc.sub, ?_, ?_, ?_⟩
  · intro x hx hd
    exact Classical.byContradiction fun hm => hd (hc.desc x hx hm)
  · intro x hx p hp he
    exact Classical.byContradiction fun hm => hn x hx (Or.inr ⟨p.hash, hc.recorded p hp hm, he⟩)
  · intro x hx he
    exact hn x hx (Or.inl (he ▸ hc.target))

theorem find?_filter_of {α : Type} (l : List α) (p q : α → Bool) (h : ∀ a, p a = true → q a = true) :
    (l.filter q).find? p = l.find? p := by
  induction l with
  | nil => rfl
  | cons a l ih =>
    by_cases hq : q a
    · simp [hq, List.find?_cons, ih]
    · have hp : p a = false := by
        cases hp : p a
        · rfl
        · exact absurd (h a hp) hq
      simp [hq, hp, ih]

theorem cutOff_findBlock {r : HeaderAnchored} {n : NodeForkChoice β σ} (_ht : Tree r n) (H : HeaderAnchored)
    {x : HeaderAnchored} (hx : x ∈ (n.cutOff H).headers) : (n.cutOff H).findBlock x = n.findBlock x := by
  unfold findBlock
  have hb : (n.cutOff H).blocks = n.blocks.filter fun (entry : ByteArray × β) =>
      (n.cutOff H).headers.any fun (remaining : HeaderAnchored) => bytesEqual remaining.hash entry.1 := rfl
  rw [hb, find?_filter_of]
  intro e he
  simp only [bytesEqual_eq, decide_eq_true_eq] at he
  exact List.any_eq_true.mpr ⟨x, hx, by simp [bytesEqual_eq, he]⟩

structure Shrinks (n n' : NodeForkChoice β σ) : Prop where
  sub : n'.headers.Sublist n.headers
  closed : ∀ x ∈ n'.headers, ∀ p ∈ n.headers, x.hashPrevious = some p.hash → p ∈ n'.headers
  blocks : ∀ x ∈ n'.headers, n'.findBlock x = n.findBlock x

theorem Shrinks.refl (n : NodeForkChoice β σ) : Shrinks n n :=
  ⟨List.Sublist.refl _, fun _ _ _ hp _ => hp, fun _ _ => rfl⟩

theorem Shrinks.trans {n1 n2 n3 : NodeForkChoice β σ} (h12 : Shrinks n1 n2) (h23 : Shrinks n2 n3) : Shrinks n1 n3 :=
  ⟨h23.sub.trans h12.sub,
    fun x hx p hp he => h23.closed x hx p (h12.closed x (h23.sub.subset hx) p hp he) he,
    fun x hx => (h23.blocks x hx).trans (h12.blocks x (h23.sub.subset hx))⟩

theorem shrinks_cutOff {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) (H : HeaderAnchored) :
    Shrinks n (n.cutOff H) :=
  have ⟨hs, _, hc, _⟩ := cutOff_spec ht H
  ⟨hs, hc, fun _ hx => cutOff_findBlock ht H hx⟩

theorem Shrinks.tree {r : HeaderAnchored} {n n' : NodeForkChoice β σ} (ht : Tree r n) (hs : Shrinks n n') : Tree r n' where
  unique := (hs.sub.map HeaderAnchored.hash).nodup ht.unique
  rootOnly := fun h hh he => ht.rootOnly h (hs.sub.subset hh) he
  linked := fun h hh z hz => by
    have ⟨p, hp, hph, hpe⟩ := ht.linked h (hs.sub.subset hh) z hz
    exact ⟨p, hs.closed h hh p hp (hph ▸ hz), hph, hpe⟩
  aboveRoot := fun h hh => ht.aboveRoot h (hs.sub.subset hh)

theorem Shrinks.lineage {r : HeaderAnchored} {n n' : NodeForkChoice β σ} (ht : Tree r n) (hs : Shrinks n n') :
    ∀ x, x ∈ n'.headers → n'.lineage x = n.lineage x := by
  have ht' := hs.tree ht
  apply lineage_induct n
  · intro x h hx
    cases hp : n'.findPrevious x with
    | none => rw [lineage_none hp, h]
    | some p =>
      have ⟨hpm, he⟩ := findPrevious_some hp
      have hh := ht'.previous hx hp
      have hf : n.findPrevious x = some p := findPrevious_of_mem ht.unique (hs.sub.subset hpm) he
      rw [lineage_some hf (by omega)] at h
      have h2 : n.lineage p ++ [x] = [] ++ [x] := h
      have h3 := (List.append_inj' h2 rfl).1
      have := mem_lineage_self n p
      rw [h3] at this
      simp at this
  · intro x p hp hlt h ih hx
    have ⟨hpm, he⟩ := findPrevious_some hp
    have hpm' := hs.closed x hx p hpm he
    rw [lineage_some (findPrevious_of_mem ht'.unique hpm' he) hlt, h, ih hpm']

def Accepts (n : NodeForkChoice β σ) (accept : σ → HeaderAnchored → β → Except String σ) :
    σ → List HeaderAnchored → σ → Prop
  | state, [], stateEnd => stateEnd = state
  | state, header :: rest, stateEnd => ∃ block stateNext, n.findBlock header = some block ∧
      accept state header block = .ok stateNext ∧ Accepts n accept stateNext rest stateEnd

theorem Accepts.congr {n n' : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ} :
    ∀ {state stateEnd : σ} {path : List HeaderAnchored}, (∀ x ∈ path, n'.findBlock x = n.findBlock x) →
      Accepts n accept state path stateEnd → Accepts n' accept state path stateEnd
  | _, _, [], _, h => h
  | _, _, x :: path, hb, ⟨block, stateNext, hf, ha, hr⟩ =>
    ⟨block, stateNext, by rw [hb x (by simp)]; exact hf, ha,
      Accepts.congr (fun y hy => hb y (by simp [hy])) hr⟩

theorem Accepts.append {n : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ} :
    ∀ {state stateEnd : σ} {l1 l2 : List HeaderAnchored},
      Accepts n accept state (l1 ++ l2) stateEnd ↔ ∃ stateMid, Accepts n accept state l1 stateMid ∧ Accepts n accept stateMid l2 stateEnd
  | state, stateEnd, [], l2 => by simp [Accepts]
  | state, stateEnd, x :: l1, l2 => by
    simp only [List.cons_append, Accepts]
    constructor
    · rintro ⟨block, stateNext, hf, ha, hr⟩
      have ⟨m, h1, h2⟩ := (Accepts.append (l1 := l1) (l2 := l2)).mp hr
      exact ⟨m, ⟨block, stateNext, hf, ha, h1⟩, h2⟩
    · rintro ⟨m, ⟨block, stateNext, hf, ha, h1⟩, h2⟩
      exact ⟨block, stateNext, hf, ha, (Accepts.append (l1 := l1) (l2 := l2)).mpr ⟨m, h1, h2⟩⟩

def Validated (n : NodeForkChoice β σ) (accept : σ → HeaderAnchored → β → Except String σ) : Prop :=
  n.tip ∈ n.headers ∧ ∃ A path stateTip, n.lineage n.tip = A ++ n.base :: path ∧ Accepts n accept n.stateBase path stateTip

def Longest (n : NodeForkChoice β σ) : Prop :=
  ∀ h ∈ n.headers, h.height > n.tip.height → ∀ path, n.getPathFromBase h = some path → ∃ step ∈ path, n.findBlock step = none

theorem Validated.base_mem {n : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ}
    (hv : Validated n accept) : n.base ∈ n.headers := by
  have ⟨htip, A, path, _, hl, _⟩ := hv
  exact lineage_sub n n.tip htip n.base (by rw [hl]; simp)

theorem getPathFromBase_congr {r : HeaderAnchored} {n n' : NodeForkChoice β σ} (ht : Tree r n) (ht' : Tree r n')
    {x : HeaderAnchored} (hx : x ∈ n.headers) (hx' : x ∈ n'.headers) (hl : n'.lineage x = n.lineage x)
    (hb : n'.base = n.base) : n'.getPathFromBase x = n.getPathFromBase x := by
  unfold getPathFromBase
  rw [getAncestors_eq ht hx, getAncestors_eq ht' hx', hl, hb]

theorem Shrinks.validated {r : HeaderAnchored} {n n' : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ}
    (ht : Tree r n) (hs : Shrinks n n') (hv : Validated n accept) (htip : n'.tip = n.tip) (hb : n'.base = n.base)
    (hsb : n'.stateBase = n.stateBase) (hm : n'.tip ∈ n'.headers) : Validated n' accept := by
  have ⟨_, A, path, s, hl, ha⟩ := hv
  have hl' : n'.lineage n'.tip = A ++ n'.base :: path := by rw [hs.lineage ht _ hm, htip, hl, hb]
  refine ⟨hm, A, path, s, hl', ?_⟩
  rw [hsb]
  refine Accepts.congr (fun x hx => hs.blocks x ?_) ha
  exact lineage_sub n' n'.tip hm x (by rw [hl']; simp [hx])

theorem Shrinks.longest {r : HeaderAnchored} {n n' : NodeForkChoice β σ} (ht : Tree r n) (hs : Shrinks n n')
    (hlong : Longest n) (htip : n'.tip = n.tip) (hb : n'.base = n.base) (hbm : n'.base ∈ n'.headers) : Longest n' := by
  have ht' := hs.tree ht
  intro h hh hgt path hp
  have hhn := hs.sub.subset hh
  rw [getPathFromBase_congr ht ht' hhn hh (hs.lineage ht h hh) hb] at hp
  have ⟨step, hstep, hnone⟩ := hlong h hhn (htip ▸ hgt) path hp
  refine ⟨step, hstep, ?_⟩
  have ⟨A, hA⟩ := lineage_of_getPathFromBase ht hhn (hb ▸ hs.sub.subset hbm) hp
  have hsm : step ∈ n'.headers := by
    rw [← hs.lineage ht h hh] at hA
    exact lineage_sub n' h hh step (by rw [hA]; simp [hstep])
  rw [hs.blocks step hsm, hnone]

theorem shrinks_of_eq {n n' : NodeForkChoice β σ} (hh : n'.headers = n.headers) (hb : n'.blocks = n.blocks) :
    Shrinks n n' := by
  refine ⟨by rw [hh]; exact List.Sublist.refl _, fun _ _ p hp _ => by rw [hh]; exact hp, fun x _ => ?_⟩
  unfold findBlock
  rw [hb]

theorem cutOff_keeps {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) (H : HeaderAnchored)
    {x : HeaderAnchored} (hx : x ∈ n.headers) (hne : ∀ a ∈ n.lineage x, a.hash ≠ H.hash) :
    x ∈ (n.cutOff H).headers := by
  refine (cutOff_spec ht H).2.1 x hx fun hd => ?_
  have ⟨y, hy, hyh⟩ := desc_lineage ht hd hx
  exact hne y hy hyh

theorem foldl_cutOff {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) (htip : n.tip ∈ n.headers) :
    ∀ (roots : List HeaderAnchored) (c : NodeForkChoice β σ), Shrinks n c → c.tip = n.tip → c.base = n.base →
      c.stateBase = n.stateBase → c.tip ∈ c.headers → (∀ R ∈ roots, ∀ a ∈ n.lineage n.tip, a.hash ≠ R.hash) →
      Shrinks n (roots.foldl cutOff c) ∧ (roots.foldl cutOff c).tip = n.tip ∧ (roots.foldl cutOff c).base = n.base ∧
        (roots.foldl cutOff c).stateBase = n.stateBase ∧ (roots.foldl cutOff c).tip ∈ (roots.foldl cutOff c).headers
  | [], c, hs, h1, h2, h3, h4, _ => ⟨hs, h1, h2, h3, h4⟩
  | R :: roots, c, hs, h1, h2, h3, h4, hr => by
    have htc := hs.tree ht
    have hkeep : c.tip ∈ (c.cutOff R).headers := by
      refine cutOff_keeps htc R h4 fun a ha => ?_
      rw [hs.lineage ht _ h4, h1] at ha
      exact hr R (by simp) a ha
    exact foldl_cutOff ht htip roots (c.cutOff R) (hs.trans (shrinks_cutOff htc R)) h1 h2 h3 hkeep
      fun R' hR' => hr R' (by simp [hR'])

theorem dropForksDeep_spec {r : HeaderAnchored} {n : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ}
    (ht : Tree r n) (hv : Validated n accept) :
    Shrinks n n.dropForksDeep ∧ n.dropForksDeep.tip = n.tip ∧ n.dropForksDeep.base = n.base ∧
      n.dropForksDeep.stateBase = n.stateBase ∧ Tree r n.dropForksDeep ∧ Validated n.dropForksDeep accept ∧
      (Longest n → Longest n.dropForksDeep) := by
  have htip := hv.1
  have ⟨hs, h1, h2, h3, h4⟩ := foldl_cutOff ht htip
    (n.headers.filter fun (header : HeaderAnchored) =>
      !n.isAncestorOfTip header &&
        match n.findPrevious header with
        | some previous => n.isAncestorOfTip previous && previous.height < n.getHeightBlockStoredOldest
        | none => false)
    n (Shrinks.refl n) rfl rfl rfl htip (by
      intro R hR a ha he
      simp only [List.mem_filter, Bool.and_eq_true, Bool.not_eq_true'] at hR
      have := (isAncestorOfTip_iff ht htip R).mpr ⟨a, ha, he⟩
      rw [hR.2.1] at this
      exact Bool.false_ne_true this)
  have hd : n.dropForksDeep = (n.headers.filter fun (header : HeaderAnchored) =>
      !n.isAncestorOfTip header &&
        match n.findPrevious header with
        | some previous => n.isAncestorOfTip previous && previous.height < n.getHeightBlockStoredOldest
        | none => false).foldl cutOff n := rfl
  rw [hd]
  refine ⟨hs, h1, h2, h3, hs.tree ht, hs.validated ht hv h1 h2 h3 h4, fun hl => hs.longest ht hl h1 h2 ?_⟩
  have := (hs.validated ht hv h1 h2 h3 h4).base_mem
  exact this

theorem validate_walk {n : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ} :
    ∀ (path : List HeaderAnchored) (reached : HeaderAnchored) (state : σ), (∀ x ∈ path, (n.findBlock x).isSome) →
      ∃ pre post stateEnd, path = pre ++ post ∧ Accepts n accept state pre stateEnd ∧
        validatePath.walk n accept reached state path = ((reached :: pre).getLast (List.cons_ne_nil _ _), stateEnd, post.head?)
  | [], reached, state, _ => ⟨[], [], state, rfl, rfl, rfl⟩
  | x :: path, reached, state, hb => by
    have hx := hb x (by simp)
    cases hf : n.findBlock x with
    | none => rw [hf] at hx; simp at hx
    | some block =>
      cases ha : accept state x block with
      | error e =>
        refine ⟨[], x :: path, state, rfl, rfl, ?_⟩
        simp [validatePath.walk, hf, ha]
      | ok stateNext =>
        have ⟨pre, post, stateEnd, hp, hacc, hw⟩ := validate_walk (n := n) (accept := accept) path x stateNext (fun y hy => hb y (by simp [hy]))
        refine ⟨x :: pre, post, stateEnd, by rw [hp]; rfl, ⟨block, stateNext, hf, ha, hacc⟩, ?_⟩
        simp only [validatePath.walk, hf, ha]
        rw [hw]
        simp

def tallestStep (isPreferred : HeaderAnchored → Bool) (tallest : Option HeaderAnchored) (header : HeaderAnchored) :
    Option HeaderAnchored :=
  match tallest with
  | none => some header
  | some current =>
    if header.height > current.height || header.height == current.height && isPreferred header && !isPreferred current then
      some header
    else
      tallest

theorem findTallest_eq (headers : List HeaderAnchored) (isPreferred : HeaderAnchored → Bool) :
    findTallest headers isPreferred = headers.foldl (tallestStep isPreferred) none := rfl

theorem tallest_fold (isPreferred : HeaderAnchored → Bool) : ∀ (l : List HeaderAnchored) (c : HeaderAnchored),
    ∃ t, l.foldl (tallestStep isPreferred) (some c) = some t ∧ (t = c ∨ t ∈ l) ∧ c.height ≤ t.height ∧
      ∀ x ∈ l, x.height ≤ t.height
  | [], c => ⟨c, rfl, Or.inl rfl, Nat.le_refl _, by simp⟩
  | x :: l, c => by
    simp only [List.foldl_cons, tallestStep]
    split
    · rename_i hc
      have ⟨t, ht, hm, hct, hl⟩ := tallest_fold isPreferred l x
      refine ⟨t, ht, ?_, ?_, ?_⟩
      · rcases hm with h | h
        · exact Or.inr (h ▸ List.mem_cons_self)
        · exact Or.inr (List.mem_cons_of_mem _ h)
      · simp only [Bool.or_eq_true, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq] at hc
        omega
      · intro y hy
        rcases List.mem_cons.mp hy with rfl | hy
        · exact hct
        · exact hl y hy
    · rename_i hc
      have ⟨t, ht, hm, hct, hl⟩ := tallest_fold isPreferred l c
      refine ⟨t, ht, ?_, hct, ?_⟩
      · rcases hm with h | h
        · exact Or.inl h
        · exact Or.inr (List.mem_cons_of_mem _ h)
      · intro y hy
        rcases List.mem_cons.mp hy with rfl | hy
        · simp only [Bool.or_eq_true, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq, not_or] at hc
          omega
        · exact hl y hy

theorem findTallest_some {headers : List HeaderAnchored} {isPreferred : HeaderAnchored → Bool} {t : HeaderAnchored}
    (h : findTallest headers isPreferred = some t) : t ∈ headers ∧ ∀ x ∈ headers, x.height ≤ t.height := by
  rw [findTallest_eq] at h
  cases headers with
  | nil => simp at h
  | cons x l =>
    simp only [List.foldl_cons, tallestStep] at h
    have ⟨t', ht', hm, hxt, hl⟩ := tallest_fold isPreferred l x
    rw [ht'] at h
    cases h
    refine ⟨?_, ?_⟩
    · rcases hm with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ h
    · intro y hy
      rcases List.mem_cons.mp hy with rfl | hy
      · exact hxt
      · exact hl y hy

theorem findTallest_none {headers : List HeaderAnchored} {isPreferred : HeaderAnchored → Bool}
    (h : findTallest headers isPreferred = none) : headers = [] := by
  rw [findTallest_eq] at h
  cases headers with
  | nil => rfl
  | cons x l =>
    simp only [List.foldl_cons, tallestStep] at h
    have ⟨t', ht', _⟩ := tallest_fold isPreferred l x
    rw [ht'] at h
    cases h

def candidate (c : NodeForkChoice β σ) (header : HeaderAnchored) : Option (HeaderAnchored × List HeaderAnchored) :=
  if header.height > c.tip.height then
    match c.getPathFromBase header with
    | some path => if path.all fun (step : HeaderAnchored) => (c.findBlock step).isSome then some (header, path) else none
    | none => none
  else
    none

theorem loop_succ (accept : σ → HeaderAnchored → β → Except String σ) (fuel : Nat) (c : NodeForkChoice β σ) :
    updateTip.loop accept (fuel + 1) c =
      match findTallest ((c.headers.filterMap c.candidate).map Prod.fst) (fun _ => false) with
      | none => c.dropForksDeep
      | some tallest =>
        match (c.headers.filterMap c.candidate).find? fun (cand : HeaderAnchored × List HeaderAnchored) => bytesEqual cand.1.hash tallest.hash with
        | none => c.dropForksDeep
        | some (_, path) =>
          match c.validatePath accept path with
          | (reached, _, rejected) =>
            updateTip.loop accept fuel (match rejected with
              | some header => ({ c with tip := reached } : NodeForkChoice β σ).cutOff header
              | none => { c with tip := reached }) := rfl

theorem loop_zero (accept : σ → HeaderAnchored → β → Except String σ) (c : NodeForkChoice β σ) :
    updateTip.loop accept 0 c = c.dropForksDeep := rfl

theorem mem_candidates {c : NodeForkChoice β σ} {t : HeaderAnchored} {path : List HeaderAnchored}
    (h : (t, path) ∈ c.headers.filterMap c.candidate) :
    t ∈ c.headers ∧ t.height > c.tip.height ∧ c.getPathFromBase t = some path ∧ ∀ s ∈ path, (c.findBlock s).isSome := by
  have ⟨a, ha, hc⟩ := List.mem_filterMap.mp h
  unfold candidate at hc
  by_cases hgt : a.height > c.tip.height
  · simp only [hgt, ↓reduceIte] at hc
    cases hp : c.getPathFromBase a with
    | none => simp only [hp] at hc; cases hc
    | some p =>
      simp only [hp] at hc
      by_cases hall : (p.all fun (step : HeaderAnchored) => (c.findBlock step).isSome) = true
      · simp only [hall, ↓reduceIte, Option.some.injEq, Prod.mk.injEq] at hc
        obtain ⟨rfl, rfl⟩ := hc
        exact ⟨ha, hgt, hp, fun s hs => List.all_eq_true.mp hall s hs⟩
      · simp only [hall] at hc
        cases hc
  · simp only [hgt, ↓reduceIte] at hc
    cases hc

theorem candidates_nil_iff {c : NodeForkChoice β σ} : c.headers.filterMap c.candidate = [] ↔ Longest c := by
  rw [List.filterMap_eq_nil_iff]
  constructor
  · intro h x hx hgt path hp
    have hc := h x hx
    unfold candidate at hc
    simp only [hgt, ↓reduceIte, hp] at hc
    refine Classical.byContradiction fun hno => ?_
    have hall : (path.all fun (step : HeaderAnchored) => (c.findBlock step).isSome) = true := by
      refine List.all_eq_true.mpr fun s hs => ?_
      cases hf : c.findBlock s with
      | none => exact absurd ⟨s, hs, hf⟩ hno
      | some _ => rfl
    simp only [hall, ↓reduceIte] at hc
    cases hc
  · intro h x hx
    unfold candidate
    by_cases hgt : x.height > c.tip.height
    · simp only [hgt, ↓reduceIte]
      cases hp : c.getPathFromBase x with
      | none => rfl
      | some path =>
        have ⟨s, hs, hn⟩ := h x hx hgt path hp
        have : (path.all fun (step : HeaderAnchored) => (c.findBlock step).isSome) = false := by
          simp only [List.all_eq_false]
          exact ⟨s, hs, by simp [hn]⟩
        simp only [this]
        rfl
    · simp only [hgt, ↓reduceIte]

theorem lineage_getLast (n : NodeForkChoice β σ) {x y : HeaderAnchored} {A B C : List HeaderAnchored}
    (hl : n.lineage x = A ++ y :: (B ++ C)) :
    n.lineage ((y :: B).getLast (List.cons_ne_nil _ _)) = A ++ y :: B := by
  have e := List.dropLast_concat_getLast (List.cons_ne_nil y B)
  have hl' : n.lineage x = (A ++ (y :: B).dropLast) ++ (y :: B).getLast (List.cons_ne_nil _ _) :: C := by
    rw [hl]
    calc A ++ y :: (B ++ C) = A ++ ((y :: B) ++ C) := rfl
      _ = A ++ (((y :: B).dropLast ++ [(y :: B).getLast (List.cons_ne_nil _ _)]) ++ C) := by rw [e]
      _ = _ := by simp
  rw [lineage_prefix n x _ _ _ hl', List.append_assoc, e]

theorem eq_of_lineage_eq (n : NodeForkChoice β σ) {x y : HeaderAnchored} (h : n.lineage x = n.lineage y) : x = y := by
  have ⟨A1, h1⟩ := lineage_last n x
  have ⟨A2, h2⟩ := lineage_last n y
  rw [h1, h2] at h
  have := (List.append_inj' h rfl).2
  simpa using this

theorem length_lt_of_sublist {α : Type} {l l' : List α} {a : α} (hs : l'.Sublist l) (ha : a ∈ l) (hn : a ∉ l') :
    l'.length < l.length := by
  rcases Nat.lt_or_ge l'.length l.length with h | h
  · exact h
  · have := hs.eq_of_length (Nat.le_antisymm hs.length_le h)
    rw [this] at hn
    exact absurd ha hn

theorem round {r : HeaderAnchored} {accept : σ → HeaderAnchored → β → Except String σ} (fuel : Nat)
    {c : NodeForkChoice β σ} (ht : Tree r c) (hv : Validated c accept) (hne : c.headers.filterMap c.candidate ≠ []) :
    ∃ c', updateTip.loop accept (fuel + 1) c = updateTip.loop accept fuel c' ∧ Shrinks c c' ∧ Validated c' accept ∧
      c'.base = c.base ∧ c'.stateBase = c.stateBase ∧ (Longest c' ∨ c'.headers.length < c.headers.length) := by
  rw [loop_succ]
  split
  · next hT =>
    have := findTallest_none hT
    rw [List.map_eq_nil_iff] at this
    exact absurd this hne
  · next T hT =>
    have ⟨hTm, hTmax⟩ := findTallest_some hT
    have ⟨⟨T', p0⟩, hTc, hT'⟩ := List.mem_map.mp hTm
    simp only at hT'
    subst hT'
    split
    · next hfind =>
      rw [List.find?_eq_none] at hfind
      exact absurd (by simp [bytesEqual_eq]) (hfind _ hTc)
    · next t' path hfind =>
      have htc := List.mem_of_find?_eq_some hfind
      have hth : t'.hash = T'.hash := by simpa [bytesEqual_eq] using List.find?_some hfind
      have ⟨ht'm, ht'gt, hp, hall⟩ := mem_candidates htc
      have ⟨hTH, _, _, _⟩ := mem_candidates hTc
      have he := eq_of_hash_eq ht.unique ht'm hTH hth
      subst he
      have hbase := hv.base_mem
      have ⟨A, hA⟩ := lineage_of_getPathFromBase ht ht'm hbase hp
      have ⟨pre, post, s, hpath, hacc, hw⟩ := validate_walk (n := c) (accept := accept) path c.base c.stateBase hall
      have hval : c.validatePath accept path = _ := hw
      rw [hval]
      simp only
      subst hpath
      have hreach := lineage_getLast c hA
      have hrm : (c.base :: pre).getLast (List.cons_ne_nil _ _) ∈ c.headers :=
        lineage_sub c t' ht'm _ (by rw [hA]; exact List.mem_append_right _ (by
          have := List.getLast_mem (List.cons_ne_nil c.base pre)
          simp only [List.mem_cons, List.mem_append] at this ⊢
          rcases this with h | h
          · exact Or.inl h
          · exact Or.inr (Or.inl h)))
      let c1 : NodeForkChoice β σ := { c with tip := (c.base :: pre).getLast (List.cons_ne_nil _ _) }
      have hs1 : Shrinks c c1 := shrinks_of_eq rfl rfl
      have hv1 : Validated c1 accept := by
        refine ⟨hrm, A, pre, s, ?_, Accepts.congr (fun x hx => hs1.blocks x ?_) hacc⟩
        · show c1.lineage ((c.base :: pre).getLast (List.cons_ne_nil _ _)) = A ++ c.base :: pre
          rw [hs1.lineage ht _ hrm, hreach]
        · exact lineage_sub c _ hrm x (by rw [hreach]; simp [hx])
      cases post with
      | nil =>
        refine ⟨c1, rfl, hs1, hv1, rfl, rfl, Or.inl ?_⟩
        have hrT : (c.base :: pre).getLast (List.cons_ne_nil _ _) = t' := by
          apply eq_of_lineage_eq c
          rw [hreach, hA]
          simp
        intro h hh hgt path' hp'
        have ht1 := hs1.tree ht
        rw [getPathFromBase_congr ht ht1 hh hh (hs1.lineage ht h hh) rfl] at hp'
        refine Classical.byContradiction fun hno => ?_
        have hall' : (path'.all fun (step : HeaderAnchored) => (c.findBlock step).isSome) = true := by
          refine List.all_eq_true.mpr fun st hst => ?_
          cases hf : c.findBlock st with
          | none => exact absurd ⟨st, hst, hf⟩ hno
          | some _ => rfl
        have hgt' : h.height > t'.height := by
          have : c1.tip = t' := hrT
          rw [this] at hgt
          exact hgt
        have hcand : c.candidate h = some (h, path') := by
          unfold candidate
          have : h.height > c.tip.height := by omega
          simp only [this, ↓reduceIte, hp', hall']
        have hmem : h ∈ (c.headers.filterMap c.candidate).map Prod.fst :=
          List.mem_map.mpr ⟨(h, path'), List.mem_filterMap.mpr ⟨h, hh, hcand⟩, rfl⟩
        have := hTmax h hmem
        omega
      | cons hd post' =>
        have hdm : hd ∈ c.headers := lineage_sub c t' ht'm hd (by rw [hA]; simp)
        have hA' : c.lineage t' = (A ++ c.base :: pre) ++ hd :: post' := by rw [hA]; simp
        have hlhd := lineage_prefix c t' _ hd post' hA'
        have hlt : ((c.base :: pre).getLast (List.cons_ne_nil _ _)).height < hd.height := by
          have hmem : (c.base :: pre).getLast (List.cons_ne_nil _ _) ∈ c.lineage hd := by
            rw [hlhd, ← hreach]
            exact List.mem_append_left _ (mem_lineage_self c _)
          refine (lineage_height c hd _ hmem).2 fun he => ?_
          have hnd := lineage_nodup c hd
          rw [hlhd, List.nodup_append] at hnd
          have : hd ∈ A ++ c.base :: pre := by
            rw [← he, ← hreach]
            exact mem_lineage_self c _
          exact hnd.2.2 hd this hd (by simp) rfl
        have ht1 := hs1.tree ht
        have hkeep : c1.tip ∈ (c1.cutOff hd).headers := by
          refine cutOff_keeps ht1 hd hrm fun a ha hah => ?_
          rw [hs1.lineage ht _ hrm] at ha
          have ham : a ∈ c.headers := lineage_sub c _ hrm a ha
          have := eq_of_hash_eq ht.unique ham hdm hah
          subst this
          have := (lineage_height c _ a ha).1
          omega
        have hs2 := shrinks_cutOff ht1 hd
        refine ⟨c1.cutOff hd, rfl, hs1.trans hs2, hs2.validated ht1 hv1 rfl rfl rfl hkeep, rfl, rfl, Or.inr ?_⟩
        have hn : hd ∉ (c1.cutOff hd).headers := fun h => (cutOff_spec ht1 hd).2.2.2 hd h rfl
        exact length_lt_of_sublist hs2.sub hdm hn

theorem loop_spec {r : HeaderAnchored} {accept : σ → HeaderAnchored → β → Except String σ} :
    ∀ (fuel : Nat) (c : NodeForkChoice β σ), Tree r c → Validated c accept → (Longest c ∨ c.headers.length ≤ fuel) →
      Shrinks c (updateTip.loop accept fuel c) ∧ Validated (updateTip.loop accept fuel c) accept ∧
        Longest (updateTip.loop accept fuel c) ∧ (updateTip.loop accept fuel c).base = c.base ∧
        (updateTip.loop accept fuel c).stateBase = c.stateBase
  | 0, c, ht, hv, hl => by
    rw [loop_zero]
    have hlong : Longest c := hl.elim id fun h => absurd (List.length_pos_of_mem hv.1) (by omega)
    have ⟨hs, _, h2, h3, _, hv', hlp⟩ := dropForksDeep_spec ht hv
    exact ⟨hs, hv', hlp hlong, h2, h3⟩
  | fuel + 1, c, ht, hv, hl => by
    by_cases hne : c.headers.filterMap c.candidate = []
    · have hlong := candidates_nil_iff.mp hne
      have heq : updateTip.loop accept (fuel + 1) c = c.dropForksDeep := by
        rw [loop_succ, hne]
        rfl
      rw [heq]
      have ⟨hs, _, h2, h3, _, hv', hlp⟩ := dropForksDeep_spec ht hv
      exact ⟨hs, hv', hlp hlong, h2, h3⟩
    · obtain ⟨c', heq, hs, hv', hb, hsb, hor⟩ := round fuel ht hv hne
      rw [heq]
      have hor' : Longest c' ∨ c'.headers.length ≤ fuel := by
        rcases hor with h | h
        · exact Or.inl h
        · right
          rcases hl with h' | h'
          · exact absurd (candidates_nil_iff.mpr h') hne
          · omega
      have ⟨hs2, hv2, hl2, hb2, hsb2⟩ := loop_spec fuel c' (hs.tree ht) hv' hor'
      exact ⟨hs.trans hs2, hv2, hl2, hb2.trans hb, hsb2.trans hsb⟩

theorem updateTip_spec {r : HeaderAnchored} {accept : σ → HeaderAnchored → β → Except String σ}
    {c : NodeForkChoice β σ} (ht : Tree r c) (hv : Validated c accept) :
    Shrinks c (c.updateTip accept) ∧ Validated (c.updateTip accept) accept ∧ Longest (c.updateTip accept) ∧
      (c.updateTip accept).base = c.base ∧ (c.updateTip accept).stateBase = c.stateBase :=
  loop_spec (c.headers.length + 1) c ht hv (Or.inr (Nat.le_succ _))

def IndexOf (stack : List (ByteArray × List TXOutputTokenAnchor)) (hash : ByteArray) (i : Nat) : Prop :=
  (stack.map Prod.fst)[i]? = some hash

theorem IndexOf.lt {stack : List (ByteArray × List TXOutputTokenAnchor)} {hash : ByteArray} {i : Nat}
    (h : IndexOf stack hash i) : i < stack.length := by
  have ⟨hi, _⟩ := List.getElem?_eq_some_iff.mp h
  simpa using hi

theorem IndexOf.unique {stack : List (ByteArray × List TXOutputTokenAnchor)} {hash : ByteArray} {i j : Nat}
    (hd : (stack.map Prod.fst).Nodup) (hi : IndexOf stack hash i) (hj : IndexOf stack hash j) : i = j :=
  (hd.getElem?_inj (by simpa using hi.lt)).mp (hi.trans hj.symm)

theorem indexOf_of_mem {stack : List (ByteArray × List TXOutputTokenAnchor)} {entry : ByteArray × List TXOutputTokenAnchor}
    (he : entry ∈ stack) : ∃ i, IndexOf stack entry.1 i := by
  obtain ⟨i, hi⟩ := List.mem_iff_getElem?.mp he
  exact ⟨i, by simp [IndexOf, hi]⟩

theorem IndexOf.append {stack more : List (ByteArray × List TXOutputTokenAnchor)} {hash : ByteArray} {i : Nat}
    (h : IndexOf stack hash i) : IndexOf (stack ++ more) hash i := by
  have hl := h.lt
  unfold IndexOf at *
  rw [List.map_append, List.getElem?_append_left (by simpa using hl)]
  exact h

theorem IndexOf.of_append {stack : List (ByteArray × List TXOutputTokenAnchor)} {top : ByteArray × List TXOutputTokenAnchor}
    {hash : ByteArray} {i : Nat} (h : IndexOf (stack ++ [top]) hash i) (hne : hash ≠ top.1) : IndexOf stack hash i := by
  unfold IndexOf at *
  rw [List.map_append] at h
  rcases Nat.lt_or_ge i stack.length with hi | hi
  · rw [List.getElem?_append_left (by simpa using hi)] at h
    exact h
  · rw [List.getElem?_append_right (by simpa using hi)] at h
    simp only [List.length_map, List.map_cons, List.map_nil] at h
    rcases Nat.lt_or_ge (i - stack.length) 1 with h1 | h1
    · have : i - stack.length = 0 := by omega
      rw [this] at h
      simp at h
      exact absurd h.symm hne
    · rw [List.getElem?_eq_none (by simpa using h1)] at h
      cases h

theorem indexOf_top (stack : List (ByteArray × List TXOutputTokenAnchor)) (top : ByteArray × List TXOutputTokenAnchor) :
    IndexOf (stack ++ [top]) top.1 stack.length := by
  simp [IndexOf]

structure Anchoring (headerRoot : HeaderAnchored) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (stack : List (ByteArray × List TXOutputTokenAnchor)) (lengthMax : Nat) (n : NodeForkChoice β σ) : Prop where
  distinct : (stack.map Prod.fst).Nodup
  rootOff : ∀ entry ∈ stack, entry.1 ≠ headerRoot.hashBlockBitcoin
  anchored : ∀ h ∈ n.headers, h ≠ headerRoot → ∃ entry ∈ stack, entry.1 = h.hashBlockBitcoin ∧
    ∃ anchor ∈ drawAnchorsWinner sha256 entry.1 entry.2, anchor.iDToken = iDToken ∧ anchor.hashBlockReferenced = h.hash
  ordered : ∀ h ∈ n.headers, ∀ p ∈ n.headers, h.hashPrevious = some p.hash → p ≠ headerRoot →
    ∃ i j, IndexOf stack h.hashBlockBitcoin i ∧ IndexOf stack p.hashBlockBitcoin j ∧ j < i
  deep : n.base = headerRoot ∨ ∃ i, IndexOf stack n.base.hashBlockBitcoin i ∧ i + 7 ≤ lengthMax
  lengthLe : stack.length ≤ lengthMax

theorem Anchoring.index {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n : NodeForkChoice β σ}
    (ha : Anchoring r sha256 iDToken stack m n) {h : HeaderAnchored} (hh : h ∈ n.headers) (hr : h ≠ r) :
    ∃ i, IndexOf stack h.hashBlockBitcoin i := by
  have ⟨entry, he, heq, _⟩ := ha.anchored h hh hr
  have ⟨i, hi⟩ := indexOf_of_mem he
  exact ⟨i, heq ▸ hi⟩

theorem Anchoring.shrink {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n n' : NodeForkChoice β σ}
    (ha : Anchoring r sha256 iDToken stack m n) (hs : n'.headers ⊆ n.headers) (hb : n'.base = n.base) :
    Anchoring r sha256 iDToken stack m n' where
  distinct := ha.distinct
  rootOff := ha.rootOff
  anchored := fun h hh hr => ha.anchored h (hs hh) hr
  ordered := fun h hh p hp he hr => ha.ordered h (hs hh) p (hs hp) he hr
  deep := hb ▸ ha.deep
  lengthLe := ha.lengthLe

theorem lineage_root {r : HeaderAnchored} {n : NodeForkChoice β σ} (hRoot : r.hashPrevious = none) :
    n.lineage r = [r] := by
  apply lineage_none
  simp [findPrevious, hRoot]

theorem lineage_index {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n : NodeForkChoice β σ}
    (hRoot : r.hashPrevious = none) (ht : Tree r n) (ha : Anchoring r sha256 iDToken stack m n) :
    ∀ x, x ∈ n.headers → ∀ y ∈ n.lineage x, y ≠ r →
      ∃ i j, IndexOf stack x.hashBlockBitcoin i ∧ IndexOf stack y.hashBlockBitcoin j ∧ j + (x.height - y.height) ≤ i := by
  apply lineage_induct n
  · intro x h hx y hy hr
    rw [h] at hy
    simp at hy
    subst hy
    have ⟨i, hi⟩ := ha.index hx hr
    exact ⟨i, i, hi, hi, by omega⟩
  · intro x p hp hlt h ih hx y hy hr
    rw [h] at hy
    rcases List.mem_append.mp hy with hy | hy
    · have ⟨hpm, he⟩ := findPrevious_some hp
      have hpr : p ≠ r := by
        intro hpr
        subst hpr
        rw [lineage_root hRoot] at hy
        simp at hy
        exact hr hy
      have ⟨i', j', hi', hj', hle⟩ := ih hpm y hy hr
      have ⟨i0, j0, hi0, hj0, hlt0⟩ := ha.ordered x hx p hpm he hpr
      have := hj0.unique ha.distinct hi'
      have hh := ht.previous hx hp
      have := (lineage_height n p y hy).1
      exact ⟨i0, j', hi0, hj', by omega⟩
    · simp at hy
      subst hy
      have ⟨i, hi⟩ := ha.index hx hr
      exact ⟨i, i, hi, hi, by omega⟩

theorem lineage_headers {n n' : NodeForkChoice β σ} (hh : n'.headers = n.headers) : ∀ x, n'.lineage x = n.lineage x := by
  have hf : ∀ x, n'.findPrevious x = n.findPrevious x := fun x => by
    unfold findPrevious findHeader
    rw [hh]
  apply lineage_induct n
  · intro x h
    rcases lineage_cases n' x with h' | ⟨p, hp, hlt, h'⟩
    · rw [h', h]
    · rw [hf] at hp
      rw [lineage_some hp hlt] at h
      have h2 : n.lineage p ++ [x] = [] ++ [x] := h
      have h3 := (List.append_inj' h2 rfl).1
      have := mem_lineage_self n p
      rw [h3] at this
      simp at this
  · intro x p hp hlt h ih
    rw [lineage_some ((hf x).trans hp) hlt, h, ih]

theorem Accepts.mono {n n' : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ}
    (hb : ∀ x block, n.findBlock x = some block → n'.findBlock x = some block) :
    ∀ {state stateEnd : σ} {path : List HeaderAnchored},
      Accepts n accept state path stateEnd → Accepts n' accept state path stateEnd
  | _, _, [], h => h
  | _, _, _ :: _, ⟨block, stateNext, hf, ha, hr⟩ => ⟨block, stateNext, hb _ _ hf, ha, Accepts.mono hb hr⟩

theorem lineage_heights {r : HeaderAnchored} {n : NodeForkChoice β σ} (ht : Tree r n) :
    ∀ x, x ∈ n.headers → ∀ k, r.height ≤ k → k ≤ x.height → ∃ y ∈ n.lineage x, y.height = k := by
  apply lineage_induct n
  · intro x h hx k hk1 hk2
    rcases Nat.lt_or_ge k x.height with hk | hk
    · have hr : x ≠ r := by
        intro he
        subst he
        omega
      have ⟨p, _, hp, hh, hl⟩ := ht.parent hx hr
      rw [h] at hl
      have h2 : [] ++ [x] = n.lineage p ++ [x] := hl
      have h3 := (List.append_inj' h2 rfl).1
      have := mem_lineage_self n p
      rw [← h3] at this
      simp at this
    · exact ⟨x, mem_lineage_self n x, by omega⟩
  · intro x p hp hlt h ih hx k hk1 hk2
    rcases Nat.lt_or_ge k x.height with hk | hk
    · have hh := ht.previous hx hp
      have ⟨y, hy, hyk⟩ := ih (findPrevious_some hp).1 k hk1 (by omega)
      exact ⟨y, by rw [h]; simp [hy], hyk⟩
    · exact ⟨x, mem_lineage_self n x, by omega⟩

def winnerStep (sha256 : ByteArray → ByteArray) (hashBlockBitcoin : ByteArray)
    (winners : List (ByteArray × TXOutputTokenAnchor)) (anchor : TXOutputTokenAnchor) : List (ByteArray × TXOutputTokenAnchor) :=
  let score := sha256 (hashBlockBitcoin ++ anchor.hashBlockReferenced ++ anchor.hashBlockPreviousReferenced)
  let isSameToken := fun (winner : ByteArray × TXOutputTokenAnchor) => bytesEqual winner.2.iDToken anchor.iDToken
  match winners.find? isSameToken with
  | none => winners ++ [(score, anchor)]
  | some (scoreWinner, _) =>
    if isLessThan score scoreWinner then
      winners.map fun (winner : ByteArray × TXOutputTokenAnchor) => if isSameToken winner then (score, anchor) else winner
    else
      winners

theorem drawAnchorsWinner_eq (sha256 : ByteArray → ByteArray) (hashBlockBitcoin : ByteArray) (anchors : List TXOutputTokenAnchor) :
    drawAnchorsWinner sha256 hashBlockBitcoin anchors = (anchors.foldl (winnerStep sha256 hashBlockBitcoin) []).map Prod.snd :=
  rfl

theorem winnerStep_nodup (sha256 : ByteArray → ByteArray) (hashBlockBitcoin : ByteArray)
    (winners : List (ByteArray × TXOutputTokenAnchor)) (anchor : TXOutputTokenAnchor)
    (h : (winners.map fun (winner : ByteArray × TXOutputTokenAnchor) => winner.2.iDToken).Nodup) :
    ((winnerStep sha256 hashBlockBitcoin winners anchor).map fun (winner : ByteArray × TXOutputTokenAnchor) => winner.2.iDToken).Nodup := by
  unfold winnerStep
  dsimp only
  split
  · next hf =>
    rw [List.find?_eq_none] at hf
    rw [List.map_append, List.nodup_append]
    refine ⟨h, by simp, ?_⟩
    intro a ha b hb
    simp only [List.map_cons, List.map_nil, List.mem_singleton] at hb
    subst hb
    simp only [List.mem_map] at ha
    obtain ⟨w, hw, rfl⟩ := ha
    intro he
    exact hf w hw (by simp [bytesEqual_eq, he])
  · split
    · rw [List.map_map]
      have : ((fun (winner : ByteArray × TXOutputTokenAnchor) => winner.2.iDToken) ∘
          fun (winner : ByteArray × TXOutputTokenAnchor) =>
            if bytesEqual winner.2.iDToken anchor.iDToken then
              (sha256 (hashBlockBitcoin ++ anchor.hashBlockReferenced ++ anchor.hashBlockPreviousReferenced), anchor)
            else winner) = fun (winner : ByteArray × TXOutputTokenAnchor) => winner.2.iDToken := by
        funext w
        simp only [Function.comp]
        by_cases hw : bytesEqual w.2.iDToken anchor.iDToken
        · simp only [hw, ↓reduceIte]
          simp [bytesEqual_eq] at hw
          exact hw.symm
        · simp only [hw]
          rfl
      rw [this]
      exact h
    · exact h

theorem filter_token_le_one (iDToken : ByteArray) :
    ∀ (anchors : List TXOutputTokenAnchor), (anchors.map TXOutputTokenAnchor.iDToken).Nodup →
      (anchors.filter fun (anchor : TXOutputTokenAnchor) => bytesEqual anchor.iDToken iDToken).length ≤ 1
  | [], _ => by simp
  | a :: anchors, h => by
    rw [List.map_cons, List.nodup_cons] at h
    by_cases ha : bytesEqual a.iDToken iDToken
    · simp only [List.filter_cons, ha, ↓reduceIte]
      have : (anchors.filter fun (anchor : TXOutputTokenAnchor) => bytesEqual anchor.iDToken iDToken) = [] := by
        rw [List.filter_eq_nil_iff]
        intro b hb hbe
        simp [bytesEqual_eq] at ha hbe
        exact h.1 (List.mem_map.mpr ⟨b, hb, hbe.trans ha.symm⟩)
      rw [this]
      simp
    · simp only [List.filter_cons, ha]
      exact filter_token_le_one iDToken anchors h.2

theorem winners_le_one (sha256 : ByteArray → ByteArray) (hashBlockBitcoin : ByteArray)
    (anchors : List TXOutputTokenAnchor) (iDToken : ByteArray) :
    ((drawAnchorsWinner sha256 hashBlockBitcoin anchors).filter fun (anchor : TXOutputTokenAnchor) =>
      bytesEqual anchor.iDToken iDToken).length ≤ 1 := by
  rw [drawAnchorsWinner_eq]
  apply filter_token_le_one
  have : ∀ (anchors : List TXOutputTokenAnchor) (winners : List (ByteArray × TXOutputTokenAnchor)),
      (winners.map fun (winner : ByteArray × TXOutputTokenAnchor) => winner.2.iDToken).Nodup →
      ((anchors.foldl (winnerStep sha256 hashBlockBitcoin) winners).map
        fun (winner : ByteArray × TXOutputTokenAnchor) => winner.2.iDToken).Nodup := by
    intro anchors
    induction anchors with
    | nil => intro winners h; exact h
    | cons a anchors ih =>
      intro winners h
      exact ih _ (winnerStep_nodup sha256 hashBlockBitcoin winners a h)
  rw [List.map_map]
  exact this anchors [] (by simp)

theorem Tree.of_headers {r : HeaderAnchored} {n n' : NodeForkChoice β σ} (ht : Tree r n) (hh : n'.headers = n.headers) :
    Tree r n' where
  unique := by rw [hh]; exact ht.unique
  rootOnly := fun h hm he => ht.rootOnly h (hh ▸ hm) he
  linked := fun h hm z hz => by rw [hh]; exact ht.linked h (hh ▸ hm) z hz
  aboveRoot := fun h hm => ht.aboveRoot h (hh ▸ hm)

theorem Anchoring.of_headers {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n n' : NodeForkChoice β σ}
    (ha : Anchoring r sha256 iDToken stack m n) (hh : n'.headers = n.headers) (hb : n'.base = n.base) :
    Anchoring r sha256 iDToken stack m n' :=
  ha.shrink (by rw [hh]; exact fun _ h => h) hb

structure Inv (headerRoot : HeaderAnchored) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (stack : List (ByteArray × List TXOutputTokenAnchor))
    (lengthMax : Nat) (n : NodeForkChoice β σ) : Prop where
  tree : Tree headerRoot n
  anchoring : Anchoring headerRoot sha256 iDToken stack lengthMax n
  validated : Validated n accept
  longest : Longest n

theorem inv_updateTip {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat}
    {c : NodeForkChoice β σ} (ht : Tree r c) (ha : Anchoring r sha256 iDToken stack m c) (hv : Validated c accept) :
    Inv r sha256 iDToken accept stack m (c.updateTip accept) := by
  have ⟨hs, hv', hl', hb, _⟩ := updateTip_spec ht hv
  exact ⟨hs.tree ht, ha.shrink hs.sub.subset hb, hv', hl'⟩

theorem inv_blockBToken {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {installAt : HeaderAnchored → σ}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n : NodeForkChoice β σ}
    (hi : Inv r sha256 iDToken accept stack m n) (hash : ByteArray) (block : β) :
    Inv r sha256 iDToken accept stack m (n.handle sha256 iDToken accept installAt (.blockBToken hash block)) := by
  cases hf : n.findHeader hash with
  | none => simp only [handle, hf]; exact hi
  | some _ =>
  cases hb : n.blocks.any fun (entry : ByteArray × β) => bytesEqual entry.1 hash with
  | true => simp only [handle, hf, hb]; exact hi
  | false =>
    simp only [handle, hf, hb]
    let c : NodeForkChoice β σ := { n with blocks := n.blocks ++ [(hash, block)] }
    have ht : Tree r c := hi.tree.of_headers rfl
    have ha : Anchoring r sha256 iDToken stack m c := hi.anchoring.of_headers rfl rfl
    have ⟨htip, A, path, s, hl, hacc⟩ := hi.validated
    refine inv_updateTip (c := c) ht ha ⟨htip, A, path, s, by rw [lineage_headers (n := n) (n' := c) rfl]; exact hl, ?_⟩
    refine Accepts.mono (n := n) (fun x b hb => ?_) hacc
    unfold findBlock at hb ⊢
    show ((n.blocks ++ [(hash, block)]).find? fun (entry : ByteArray × β) => bytesEqual entry.1 x.hash).map Prod.snd = some b
    rw [List.find?_append]
    cases hf : n.blocks.find? (fun (entry : ByteArray × β) => bytesEqual entry.1 x.hash) with
    | none => rw [hf] at hb; cases hb
    | some e => rw [hf] at hb; simpa using hb

theorem Anchoring.push {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n : NodeForkChoice β σ}
    (ha : Anchoring r sha256 iDToken stack m n) {hash : ByteArray} {anchors : List TXOutputTokenAnchor}
    (hfresh : ∀ entry ∈ stack, entry.1 ≠ hash) (hroot : hash ≠ r.hashBlockBitcoin) :
    Anchoring r sha256 iDToken (stack ++ [(hash, anchors)]) (max m (stack ++ [(hash, anchors)]).length) n where
  distinct := by
    rw [List.map_append, List.nodup_append]
    refine ⟨ha.distinct, by simp, ?_⟩
    intro a ha' b hb
    simp only [List.map_cons, List.map_nil, List.mem_singleton] at hb
    subst hb
    have ⟨e, he, hea⟩ := List.mem_map.mp ha'
    rw [← hea]
    exact hfresh e he
  rootOff := by
    intro entry he
    rcases List.mem_append.mp he with he | he
    · exact ha.rootOff entry he
    · simp at he
      rw [he]
      exact hroot
  anchored := fun h hh hr => by
    have ⟨entry, he, h1, h2⟩ := ha.anchored h hh hr
    exact ⟨entry, List.mem_append_left _ he, h1, h2⟩
  ordered := fun h hh p hp he hr => by
    have ⟨i, j, hi, hj, hij⟩ := ha.ordered h hh p hp he hr
    exact ⟨i, j, hi.append, hj.append, hij⟩
  deep := by
    rcases ha.deep with h | ⟨i, hi, hm⟩
    · exact Or.inl h
    · exact Or.inr ⟨i, hi.append, by omega⟩
  lengthLe := by omega

theorem insert_spec {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat}
    {n : NodeForkChoice β σ} (ht : Tree r n) (ha : Anchoring r sha256 iDToken stack m n) (hv : Validated n accept)
    {hash : ByteArray} {anchors : List TXOutputTokenAnchor}
    (hfresh : ∀ entry ∈ stack, entry.1 ≠ hash) (hroot : hash ≠ r.hashBlockBitcoin)
    {a : TXOutputTokenAnchor} (hwin : a ∈ drawAnchorsWinner sha256 hash anchors) (hid : a.iDToken = iDToken) :
    Tree r (n.insertHeaderPlaceholder hash a) ∧
      Anchoring r sha256 iDToken (stack ++ [(hash, anchors)]) (max m (stack ++ [(hash, anchors)]).length)
        (n.insertHeaderPlaceholder hash a) ∧
      Validated (n.insertHeaderPlaceholder hash a) accept ∧ (n.insertHeaderPlaceholder hash a).tip = n.tip ∧
      (n.insertHeaderPlaceholder hash a).base = n.base ∧ (n.insertHeaderPlaceholder hash a).stateBase = n.stateBase ∧
      (n.insertHeaderPlaceholder hash a).blocks = n.blocks := by
  have hpush := ha.push (anchors := anchors) hfresh hroot
  have hsame : Tree r n ∧ Anchoring r sha256 iDToken (stack ++ [(hash, anchors)]) (max m (stack ++ [(hash, anchors)]).length) n ∧
      Validated n accept ∧ n.tip = n.tip ∧ n.base = n.base ∧ n.stateBase = n.stateBase ∧ n.blocks = n.blocks :=
    ⟨ht, hpush, hv, rfl, rfl, rfl, rfl⟩
  unfold insertHeaderPlaceholder
  cases hf1 : n.findHeader a.hashBlockReferenced with
  | some _ => exact hsame
  | none =>
    cases hf2 : n.findHeader a.hashBlockPreviousReferenced with
    | none => exact hsame
    | some prev =>
      simp only
      split
      · rename_i hge
        let P : HeaderAnchored :=
          { hash := a.hashBlockReferenced, hashPrevious := some a.hashBlockPreviousReferenced,
            height := prev.height + 1, hashBlockBitcoin := hash }
        let c : NodeForkChoice β σ := { n with headers := n.headers ++ [P] }
        show Tree r c ∧ Anchoring r sha256 iDToken (stack ++ [(hash, anchors)]) (max m (stack ++ [(hash, anchors)]).length) c ∧
          Validated c accept ∧ c.tip = n.tip ∧ c.base = n.base ∧ c.stateBase = n.stateBase ∧ c.blocks = n.blocks
        have hP : ∀ h ∈ n.headers, h.hash ≠ P.hash := findHeader_none hf1
        have ⟨hprev, hprevh⟩ := findHeader_some hf2
        have hmem : ∀ x, x ∈ c.headers ↔ x ∈ n.headers ∨ x = P := fun x => by
          show x ∈ n.headers ++ [P] ↔ _
          simp
        have ht' : Tree r c := by
          refine ⟨?_, ?_, ?_, ?_⟩
          · show ((n.headers ++ [P]).map HeaderAnchored.hash).Nodup
            rw [List.map_append, List.nodup_append]
            refine ⟨ht.unique, by simp, ?_⟩
            intro x hx y hy
            simp only [List.map_cons, List.map_nil, List.mem_singleton] at hy
            subst hy
            have ⟨e, he, hex⟩ := List.mem_map.mp hx
            rw [← hex]
            exact hP e he
          · intro h hh he
            rcases (hmem h).mp hh with hh | rfl
            · exact ht.rootOnly h hh he
            · cases he
          · intro h hh z hz
            rcases (hmem h).mp hh with hh | rfl
            · have ⟨p, hp, h1, h2⟩ := ht.linked h hh z hz
              exact ⟨p, (hmem p).mpr (Or.inl hp), h1, h2⟩
            · simp only [P, Option.some.injEq] at hz
              exact ⟨prev, (hmem prev).mpr (Or.inl hprev), hprevh.trans hz, rfl⟩
          · intro h hh
            rcases (hmem h).mp hh with hh | rfl
            · exact ht.aboveRoot h hh
            · have := ht.aboveRoot prev hprev
              show r.height ≤ prev.height + 1
              omega
        have hnoP : ∀ x ∈ n.headers, ∀ p, x.hashPrevious = some p.hash → p ≠ P := by
          intro x hx p he hp
          subst hp
          have ⟨q, hq, hqh, _⟩ := ht.linked x hx _ he
          exact hP q hq hqh
        have hsh : Shrinks c n := by
          refine ⟨List.sublist_append_left _ _, ?_, fun _ _ => rfl⟩
          intro x hx p hp he
          rcases (hmem p).mp hp with hp | rfl
          · exact hp
          · exact absurd rfl (hnoP x hx _ he)
        have ⟨htip, A, path, s, hl, hacc⟩ := hv
        have hv' : Validated c accept := by
          refine ⟨(hmem _).mpr (Or.inl htip), A, path, s, ?_, Accepts.congr (n := n) (fun _ _ => rfl) hacc⟩
          rw [← hsh.lineage ht' n.tip htip]
          exact hl
        have hc : ∀ x ∈ c.headers, x ≠ P → x ∈ n.headers := fun x hx hne =>
          ((hmem x).mp hx).resolve_right hne
        refine ⟨ht', ?_, hv', rfl, rfl, rfl, rfl⟩
        refine ⟨hpush.distinct, hpush.rootOff, ?_, ?_, hpush.deep, hpush.lengthLe⟩
        · intro h hh hr
          rcases (hmem h).mp hh with hh | rfl
          · exact hpush.anchored h hh hr
          · exact ⟨(hash, anchors), List.mem_append_right _ (by simp), rfl, a, hwin, hid, rfl⟩
        · intro h hh p hp he hr
          rcases (hmem h).mp hh with hh | rfl
          · rcases (hmem p).mp hp with hp | rfl
            · exact hpush.ordered h hh p hp he hr
            · exact absurd rfl (hnoP h hh _ he)
          · rcases (hmem p).mp hp with hpn | rfl
            · simp only [P, Option.some.injEq] at he
              have hpe : p = prev := eq_of_hash_eq ht.unique hpn hprev (he.symm.trans hprevh.symm)
              have ⟨j, hj⟩ := ha.index hpn hr
              rw [hpe] at hj
              rw [hpe]
              exact ⟨stack.length, j, indexOf_top stack (hash, anchors), hj.append, hj.lt⟩
            · simp only [P, Option.some.injEq] at he
              exact absurd (hprevh.trans he) (hP prev hprev)
      · exact hsame

theorem inserted_spec {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat}
    {n : NodeForkChoice β σ} (ht : Tree r n) (ha : Anchoring r sha256 iDToken stack m n) (hv : Validated n accept)
    {hash : ByteArray} {anchors : List TXOutputTokenAnchor}
    (hfresh : ∀ entry ∈ stack, entry.1 ≠ hash) (hroot : hash ≠ r.hashBlockBitcoin) :
    ∀ (winners : List TXOutputTokenAnchor), winners.length ≤ 1 →
      (∀ a ∈ winners, a ∈ drawAnchorsWinner sha256 hash anchors ∧ a.iDToken = iDToken) →
      Tree r (winners.foldl (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) n) ∧
      Anchoring r sha256 iDToken (stack ++ [(hash, anchors)]) (max m (stack ++ [(hash, anchors)]).length)
        (winners.foldl (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) n) ∧
      Validated (winners.foldl (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) n) accept ∧
      (winners.foldl (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) n).tip = n.tip ∧
      (winners.foldl (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) n).base = n.base ∧
      (winners.foldl (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) n).stateBase = n.stateBase
  | [], _, _ => ⟨ht, ha.push hfresh hroot, hv, rfl, rfl, rfl⟩
  | [a], _, hw => by
    have ⟨h1, h2, h3, h4, h5, h6, _⟩ := insert_spec (accept := accept) ht ha hv hfresh hroot (hw a (by simp)).1 (hw a (by simp)).2
    exact ⟨h1, h2, h3, h4, h5, h6⟩
  | _ :: _ :: _, hl, _ => by simp at hl

def preferenceResync (c : NodeForkChoice β σ) (header : HeaderAnchored) : Bool :=
  c.isAncestorOfTip header || (c.getAncestors header).any fun (ancestor : HeaderAnchored) => bytesEqual ancestor.hash c.tip.hash

theorem resync_eq (c : NodeForkChoice β σ) (installAt : HeaderAnchored → σ) :
    c.resyncWhenBehindWindowStored installAt =
      match findTallest c.headers c.preferenceResync with
      | some tallest =>
        if c.tip.height + COUNT_MAX_BLOCKS_STORED < tallest.height then
          match (c.getAncestors tallest).find? fun (ancestor : HeaderAnchored) => ancestor.height == tallest.height - COUNT_MAX_BLOCKS_STORED with
          | some baseNew => { c with blocks := [], base := baseNew, stateBase := installAt baseNew, tip := baseNew }
          | none => c
        else c
      | none => c := rfl

theorem resync_cases {r : HeaderAnchored} {c : NodeForkChoice β σ} (installAt : HeaderAnchored → σ) (ht : Tree r c)
    (htip : c.tip ∈ c.headers) :
    (∃ tallest baseNew, findTallest c.headers c.preferenceResync = some tallest ∧
      c.tip.height + COUNT_MAX_BLOCKS_STORED < tallest.height ∧ baseNew ∈ c.lineage tallest ∧
      baseNew.height = tallest.height - COUNT_MAX_BLOCKS_STORED ∧ baseNew ∈ c.getAncestors tallest ∧
      c.resyncWhenBehindWindowStored installAt =
        { c with blocks := [], base := baseNew, stateBase := installAt baseNew, tip := baseNew }) ∨
    ((¬∃ tallest, findTallest c.headers c.preferenceResync = some tallest ∧
      c.tip.height + COUNT_MAX_BLOCKS_STORED < tallest.height) ∧ c.resyncWhenBehindWindowStored installAt = c) := by
  cases hT : findTallest c.headers c.preferenceResync with
  | none =>
    right
    refine ⟨fun ⟨T, hT', _⟩ => ?_, ?_⟩
    · cases hT'
    · rw [resync_eq, hT]
  | some T =>
    by_cases hgt : c.tip.height + COUNT_MAX_BLOCKS_STORED < T.height
    · have hTm := (findTallest_some hT).1
      cases hf : (c.getAncestors T).find? fun (ancestor : HeaderAnchored) => ancestor.height == T.height - COUNT_MAX_BLOCKS_STORED with
      | none =>
        exfalso
        rw [List.find?_eq_none, getAncestors_eq ht hTm] at hf
        have ⟨y, hy, hyh⟩ := lineage_heights ht T hTm (T.height - COUNT_MAX_BLOCKS_STORED)
          (by have := ht.aboveRoot _ htip; omega) (by omega)
        exact hf y hy (by simp [hyh])
      | some baseNew =>
        left
        have hmem := List.mem_of_find?_eq_some hf
        have hh := List.find?_some hf
        simp only [beq_iff_eq] at hh
        refine ⟨T, baseNew, rfl, hgt, ?_, hh, hmem, ?_⟩
        · rw [getAncestors_eq ht hTm] at hmem
          exact hmem
        · rw [resync_eq, hT]
          simp only [hgt, ↓reduceIte, hf]
    · right
      refine ⟨fun ⟨T', hT', hgt'⟩ => ?_, ?_⟩
      · cases hT'
        exact hgt hgt'
      · rw [resync_eq, hT]
        simp only [hgt, ↓reduceIte]

theorem resync_spec {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat}
    {c : NodeForkChoice β σ} (installAt : HeaderAnchored → σ) (hRoot : r.hashPrevious = none) (ht : Tree r c)
    (ha : Anchoring r sha256 iDToken stack m c) (hv : Validated c accept) :
    Tree r (c.resyncWhenBehindWindowStored installAt) ∧
      Anchoring r sha256 iDToken stack m (c.resyncWhenBehindWindowStored installAt) ∧
      Validated (c.resyncWhenBehindWindowStored installAt) accept := by
  rcases resync_cases installAt ht hv.1 with ⟨T, baseNew, hT, hgt, hbl, hbh, _, he⟩ | ⟨_, he⟩
  · rw [he]
    have hTm := (findTallest_some hT).1
    have hbm : baseNew ∈ c.headers := lineage_sub c T hTm baseNew hbl
    refine ⟨ht.of_headers rfl, ⟨ha.distinct, ha.rootOff, ha.anchored, ha.ordered, ?_, ha.lengthLe⟩, ?_⟩
    · right
      have hroot := ht.aboveRoot _ hv.1
      have hbr : baseNew ≠ r := by
        intro hb
        subst hb
        omega
      have ⟨i, j, hi, hj, hle⟩ := lineage_index hRoot ht ha T hTm baseNew hbl hbr
      have := hi.lt
      have := ha.lengthLe
      have hc : COUNT_MAX_BLOCKS_STORED = 2054 := rfl
      exact ⟨j, hj, by omega⟩
    · have ⟨A, hA⟩ := lineage_last c baseNew
      have hl2 := lineage_headers (n := c)
        (n' := ({ c with blocks := [], base := baseNew, stateBase := installAt baseNew, tip := baseNew } : NodeForkChoice β σ))
        rfl baseNew
      exact ⟨hbm, A, [], installAt baseNew, hl2.trans hA, rfl⟩
  · rw [he]
    exact ⟨ht, ha, hv⟩

theorem inv_blockBitcoin {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {installAt : HeaderAnchored → σ}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n : NodeForkChoice β σ}
    (hRoot : r.hashPrevious = none) (hi : Inv r sha256 iDToken accept stack m n) (hash : ByteArray)
    (anchors : List TXOutputTokenAnchor) (hfresh : ∀ entry ∈ stack, entry.1 ≠ hash) (hroot : hash ≠ r.hashBlockBitcoin) :
    Inv r sha256 iDToken accept (stack ++ [(hash, anchors)]) (max m (stack ++ [(hash, anchors)]).length)
      (n.handle sha256 iDToken accept installAt (.blockBitcoin hash anchors)) := by
  have ⟨h1, h2, h3, _, _, _⟩ := inserted_spec (accept := accept) (anchors := anchors) hi.tree hi.anchoring hi.validated hfresh hroot
    ((drawAnchorsWinner sha256 hash anchors).filter fun (anchor : TXOutputTokenAnchor) => bytesEqual anchor.iDToken iDToken)
    (winners_le_one sha256 hash anchors iDToken)
    (fun a ha => by
      simp only [List.mem_filter, bytesEqual_eq, decide_eq_true_eq] at ha
      exact ha)
  have ⟨g1, g2, g3⟩ := resync_spec (accept := accept) installAt hRoot h1 h2 h3
  exact inv_updateTip g1 g2 g3

def rollStep (current : NodeForkChoice β σ) (header : HeaderAnchored) : NodeForkChoice β σ :=
  let current :=
    if current.isAncestorOfTip header then
      match current.findPrevious header with
      | some previous => { current with tip := previous }
      | none => current
    else
      current
  current.cutOff header

theorem cut_spec {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat}
    {c : NodeForkChoice β σ} (ht : Tree r c) (ha : Anchoring r sha256 iDToken stack m c) (hv : Validated c accept)
    (H : HeaderAnchored) (hkeep : ∀ a ∈ c.lineage c.tip, a.hash ≠ H.hash) :
    Tree r (c.cutOff H) ∧ Anchoring r sha256 iDToken stack m (c.cutOff H) ∧ Validated (c.cutOff H) accept ∧
      (c.cutOff H).headers.Sublist c.headers ∧ (c.cutOff H).base = c.base ∧ (c.cutOff H).stateBase = c.stateBase ∧
      ∀ x ∈ (c.cutOff H).headers, x.hash ≠ H.hash := by
  have hs := shrinks_cutOff ht H
  have hk := cutOff_keeps ht H hv.1 hkeep
  exact ⟨hs.tree ht, ha.shrink hs.sub.subset rfl, hs.validated ht hv rfl rfl rfl hk, hs.sub, rfl, rfl,
    (cutOff_spec ht H).2.2.2⟩

theorem rollStep_spec {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {ys : List (ByteArray × List TXOutputTokenAnchor)}
    {hash : ByteArray} {anchors : List TXOutputTokenAnchor} {m : Nat} {n0 c : NodeForkChoice β σ}
    (hRoot : r.hashPrevious = none) (hu0 : (n0.headers.map HeaderAnchored.hash).Nodup) (hm : m ≤ ys.length + 6)
    (ht : Tree r c) (ha : Anchoring r sha256 iDToken (ys ++ [(hash, anchors)]) m c) (hv : Validated c accept)
    (hsub : c.headers.Sublist n0.headers) {H : HeaderAnchored} (hH : H ∈ n0.headers) (hHb : H.hashBlockBitcoin = hash) :
    Tree r (rollStep c H) ∧ Anchoring r sha256 iDToken (ys ++ [(hash, anchors)]) m (rollStep c H) ∧
      Validated (rollStep c H) accept ∧ (rollStep c H).headers.Sublist c.headers ∧ (rollStep c H).base = c.base ∧
      (rollStep c H).stateBase = c.stateBase ∧ ∀ x ∈ (rollStep c H).headers, x.hash ≠ H.hash := by
  have hHr : H ≠ r := by
    intro he
    subst he
    exact ha.rootOff (hash, anchors) (List.mem_append_right _ (by simp)) hHb.symm
  have htop := indexOf_top ys (hash, anchors)
  unfold rollStep
  by_cases hanc : c.isAncestorOfTip H = true
  · simp only [hanc, ↓reduceIte]
    have ⟨a, haL, hah⟩ := (isAncestorOfTip_iff ht hv.1 H).mp hanc
    have ham : a ∈ c.headers := lineage_sub c c.tip hv.1 a haL
    have hae : a = H := eq_of_hash_eq hu0 (hsub.subset ham) hH hah
    subst hae
    have hat : a = c.tip := by
      refine Classical.byContradiction fun hne => ?_
      have ⟨i, j, hi, hj, hle⟩ := lineage_index hRoot ht ha c.tip hv.1 a haL hHr
      have hlt := (lineage_height c c.tip a haL).2 hne
      rw [hHb] at hj
      have := hj.unique ha.distinct htop
      have := hi.lt
      simp at this
      omega
    have htr : c.tip ≠ r := hat ▸ hHr
    have ⟨p, hpm, hp, hph, hlp⟩ := ht.parent hv.1 htr
    rw [← hat] at hp
    simp only [hp]
    let c1 : NodeForkChoice β σ := { c with tip := p }
    have ⟨_, A, path, s, hl, hacc⟩ := hv
    have hbt : c.base ≠ c.tip := by
      intro hbt
      rcases ha.deep with h | ⟨i, hi, him⟩
      · exact htr (hbt ▸ h)
      · rw [hbt, ← hat, hHb] at hi
        have := hi.unique ha.distinct htop
        omega
    have ⟨path', mid, hl', hacc'⟩ : ∃ path' mid, c.lineage p = A ++ c.base :: path' ∧ Accepts c accept c.stateBase path' mid := by
      rcases List.eq_nil_or_concat path with rfl | ⟨path', z, rfl⟩
      · rw [hlp] at hl
        have := (List.append_inj' (hl.trans (by simp : A ++ [c.base] = A ++ [c.base])) rfl).2
        simp at this
        exact absurd this.symm hbt
      · rw [List.concat_eq_append] at hl hacc
        have h2 : c.lineage p ++ [c.tip] = (A ++ c.base :: path') ++ [z] := by rw [← hlp, hl]; simp
        have ⟨mid, hmid, _⟩ := (Accepts.append (l1 := path') (l2 := [z])).mp hacc
        exact ⟨path', mid, (List.append_inj' h2 rfl).1, hmid⟩
    have ht1 : Tree r c1 := ht.of_headers rfl
    have ha1 : Anchoring r sha256 iDToken (ys ++ [(hash, anchors)]) m c1 := ha.of_headers rfl rfl
    have hlc : ∀ x, c1.lineage x = c.lineage x := lineage_headers (n := c) (n' := c1) rfl
    have hv1 : Validated c1 accept :=
      ⟨hpm, A, path', mid, by rw [hlc]; exact hl', Accepts.mono (n := c) (n' := c1) (fun _ _ h => h) hacc'⟩
    have hkeep : ∀ a' ∈ c1.lineage c1.tip, a'.hash ≠ a.hash := by
      intro a' ha' he
      rw [hlc] at ha'
      have ham' := lineage_sub c p hpm a' ha'
      have := eq_of_hash_eq ht.unique ham' ham he
      subst this
      have := (lineage_height c p _ ha').1
      rw [hat] at this
      omega
    exact cut_spec ht1 ha1 hv1 a hkeep
  · simp only [hanc]
    refine cut_spec ht ha hv H fun a haL hah => hanc ?_
    exact (isAncestorOfTip_iff ht hv.1 H).mpr ⟨a, haL, hah⟩

theorem rollFold_spec {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {ys : List (ByteArray × List TXOutputTokenAnchor)}
    {hash : ByteArray} {anchors : List TXOutputTokenAnchor} {m : Nat} {n0 : NodeForkChoice β σ}
    (hRoot : r.hashPrevious = none) (hu0 : (n0.headers.map HeaderAnchored.hash).Nodup) (hm : m ≤ ys.length + 6) :
    ∀ (Hs : List HeaderAnchored) (c : NodeForkChoice β σ), (∀ H ∈ Hs, H ∈ n0.headers ∧ H.hashBlockBitcoin = hash) →
      Tree r c → Anchoring r sha256 iDToken (ys ++ [(hash, anchors)]) m c → Validated c accept →
      c.headers.Sublist n0.headers →
      Tree r (Hs.foldl rollStep c) ∧ Anchoring r sha256 iDToken (ys ++ [(hash, anchors)]) m (Hs.foldl rollStep c) ∧
        Validated (Hs.foldl rollStep c) accept ∧ (Hs.foldl rollStep c).headers.Sublist c.headers ∧
        (Hs.foldl rollStep c).base = c.base ∧ (Hs.foldl rollStep c).stateBase = c.stateBase ∧
        ∀ H ∈ Hs, ∀ x ∈ (Hs.foldl rollStep c).headers, x.hash ≠ H.hash
  | [], c, _, ht, ha, hv, _ => ⟨ht, ha, hv, List.Sublist.refl _, rfl, rfl, by simp⟩
  | H :: Hs, c, hHs, ht, ha, hv, hsub => by
    have ⟨hH, hHb⟩ := hHs H (by simp)
    have ⟨t1, a1, v1, s1, b1, sb1, x1⟩ := rollStep_spec hRoot hu0 hm ht ha hv hsub hH hHb
    have ⟨t2, a2, v2, s2, b2, sb2, x2⟩ := rollFold_spec hRoot hu0 hm Hs (rollStep c H)
      (fun H' hH' => hHs H' (by simp [hH'])) t1 a1 v1 (s1.trans hsub)
    refine ⟨t2, a2, v2, s2.trans s1, b2.trans b1, sb2.trans sb1, ?_⟩
    intro H' hH' x hx
    rcases List.mem_cons.mp hH' with rfl | hH'
    · exact x1 x (s2.subset hx)
    · exact x2 H' hH' x hx

theorem Anchoring.pop {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {ys : List (ByteArray × List TXOutputTokenAnchor)} {hash : ByteArray} {anchors : List TXOutputTokenAnchor} {m : Nat}
    {c : NodeForkChoice β σ} (ha : Anchoring r sha256 iDToken (ys ++ [(hash, anchors)]) m c)
    (hoff : ∀ x ∈ c.headers, x.hashBlockBitcoin ≠ hash) (hbase : c.base ∈ c.headers) :
    Anchoring r sha256 iDToken ys m c where
  distinct := by
    have := ha.distinct
    rw [List.map_append, List.nodup_append] at this
    exact this.1
  rootOff := fun e he => ha.rootOff e (List.mem_append_left _ he)
  anchored := fun h hh hr => by
    have ⟨entry, he, h1, h2⟩ := ha.anchored h hh hr
    refine ⟨entry, ?_, h1, h2⟩
    rcases List.mem_append.mp he with he | he
    · exact he
    · simp at he
      subst he
      exact absurd h1.symm (hoff h hh)
  ordered := fun h hh p hp he hr => by
    have ⟨i, j, hi, hj, hij⟩ := ha.ordered h hh p hp he hr
    exact ⟨i, j, hi.of_append (hoff h hh), hj.of_append (hoff p hp), hij⟩
  deep := by
    rcases ha.deep with h | ⟨i, hi, hm⟩
    · exact Or.inl h
    · exact Or.inr ⟨i, hi.of_append (hoff _ hbase), hm⟩
  lengthLe := by
    have := ha.lengthLe
    simp at this
    omega

theorem inv_rollBack {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {installAt : HeaderAnchored → σ}
    {ys : List (ByteArray × List TXOutputTokenAnchor)} {hash : ByteArray} {anchors : List TXOutputTokenAnchor} {m : Nat}
    {n : NodeForkChoice β σ} (hRoot : r.hashPrevious = none)
    (hi : Inv r sha256 iDToken accept (ys ++ [(hash, anchors)]) m n) (hm : m ≤ ys.length + 6) :
    Inv r sha256 iDToken accept ys m (n.handle sha256 iDToken accept installAt (.rollBackBlockBitcoin hash)) := by
  have heq : n.handle sha256 iDToken accept installAt (.rollBackBlockBitcoin hash) =
      ((n.headers.filter fun (header : HeaderAnchored) => bytesEqual header.hashBlockBitcoin hash).foldl rollStep n).updateTip accept :=
    rfl
  rw [heq]
  have ⟨t, a, v, s, _, _, x⟩ := rollFold_spec (accept := accept) (anchors := anchors) hRoot hi.tree.unique hm
    (n.headers.filter fun (header : HeaderAnchored) => bytesEqual header.hashBlockBitcoin hash) n
    (fun H hH => by
      simp only [List.mem_filter, bytesEqual_eq, decide_eq_true_eq] at hH
      exact hH)
    hi.tree hi.anchoring hi.validated (List.Sublist.refl _)
  refine inv_updateTip t (a.pop ?_ v.base_mem) v
  intro y hy hyb
  have hyn := s.subset hy
  exact x y (List.mem_filter.mpr ⟨hyn, by simp [bytesEqual_eq, hyb]⟩) y hy rfl

def stackNext (stack : List (ByteArray × List TXOutputTokenAnchor)) :
    EventForkChoice β → List (ByteArray × List TXOutputTokenAnchor)
  | .blockBitcoin hash anchors => stack ++ [(hash, anchors)]
  | .rollBackBlockBitcoin _ => stack.dropLast
  | .blockBToken _ _ => stack

def historyBitcoin (events : List (EventForkChoice β)) : List (ByteArray × List TXOutputTokenAnchor) × Nat :=
  events.foldl
    (fun (history : List (ByteArray × List TXOutputTokenAnchor) × Nat) (event : EventForkChoice β) =>
      (stackNext history.1 event, max history.2 (stackNext history.1 event).length))
    ([], 0)

def stackBitcoin (events : List (EventForkChoice β)) : List (ByteArray × List TXOutputTokenAnchor) :=
  (historyBitcoin events).1

def IsEventValid (hashBlockBitcoinRoot : ByteArray) (stack : List (ByteArray × List TXOutputTokenAnchor))
    (lengthMax : Nat) : EventForkChoice β → Prop
  | .blockBitcoin hash _ => hash ≠ hashBlockBitcoinRoot ∧ ∀ entry ∈ stack, entry.1 ≠ hash
  | .rollBackBlockBitcoin hash => ∃ anchors, stack.getLast? = some (hash, anchors) ∧ lengthMax ≤ stack.length + 5
  | .blockBToken _ _ => True

def IsBitcoinStack (hashBlockBitcoinRoot : ByteArray) (events : List (EventForkChoice β)) : Prop :=
  ∀ eventsBefore event eventsAfter, events = eventsBefore ++ event :: eventsAfter →
    IsEventValid hashBlockBitcoinRoot (historyBitcoin eventsBefore).1 (historyBitcoin eventsBefore).2 event

def run (headerRoot : HeaderAnchored) (stateRoot : σ) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (installAt : HeaderAnchored → σ)
    (events : List (EventForkChoice β)) : NodeForkChoice β σ :=
  events.foldl (fun (node : NodeForkChoice β σ) (event : EventForkChoice β) => node.handle sha256 iDToken accept installAt event)
    (create headerRoot stateRoot)

theorem inv_step {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {installAt : HeaderAnchored → σ}
    {stack : List (ByteArray × List TXOutputTokenAnchor)} {m : Nat} {n : NodeForkChoice β σ}
    (hRoot : r.hashPrevious = none) (hi : Inv r sha256 iDToken accept stack m n) (event : EventForkChoice β)
    (hvalid : IsEventValid r.hashBlockBitcoin stack m event) :
    Inv r sha256 iDToken accept (stackNext stack event) (max m (stackNext stack event).length)
      (n.handle sha256 iDToken accept installAt event) := by
  cases event with
  | blockBitcoin hash anchors => exact inv_blockBitcoin hRoot hi hash anchors hvalid.2 hvalid.1
  | rollBackBlockBitcoin hash =>
    have ⟨anchors, hl, hm⟩ := hvalid
    have ⟨ys, hys⟩ := List.getLast?_eq_some_iff.mp hl
    subst hys
    have hs : stackNext (ys ++ [(hash, anchors)]) (EventForkChoice.rollBackBlockBitcoin hash : EventForkChoice β) = ys := by
      simp [stackNext]
    have hle := hi.anchoring.lengthLe
    simp only [List.length_append, List.length_cons, List.length_nil] at hle hm
    rw [hs, Nat.max_eq_left (by omega)]
    exact inv_rollBack hRoot hi (by omega)
  | blockBToken hash block =>
    show Inv r sha256 iDToken accept stack (max m stack.length) _
    rw [Nat.max_eq_left hi.anchoring.lengthLe]
    exact inv_blockBToken hi hash block

theorem inv_create {r : HeaderAnchored} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} (stateRoot : σ) (hRoot : r.hashPrevious = none) :
    Inv r sha256 iDToken accept [] 0 (create r stateRoot : NodeForkChoice β σ) := by
  have hmem : ∀ h, h ∈ (create r stateRoot : NodeForkChoice β σ).headers ↔ h = r := fun h => by
    simp [create]
  refine ⟨⟨by simp [create], fun h hh _ => (hmem h).mp hh, ?_, ?_⟩, ⟨by simp, by simp, ?_, ?_, Or.inl rfl, by simp⟩, ?_, ?_⟩
  · intro h hh z hz
    rw [(hmem h).mp hh, hRoot] at hz
    cases hz
  · intro h hh
    rw [(hmem h).mp hh]
    exact Nat.le_refl _
  · intro h hh hr
    exact absurd ((hmem h).mp hh) hr
  · intro h hh p hp _ hr
    exact absurd ((hmem p).mp hp) hr
  · refine ⟨(hmem r).mpr rfl, [], [], stateRoot, ?_, rfl⟩
    exact lineage_root hRoot
  · intro h hh hgt
    rw [(hmem h).mp hh] at hgt
    exact absurd hgt (Nat.lt_irrefl _)

theorem inv_run {r : HeaderAnchored} {stateRoot : σ} {sha256 : ByteArray → ByteArray} {iDToken : ByteArray}
    {accept : σ → HeaderAnchored → β → Except String σ} {installAt : HeaderAnchored → σ} (hRoot : r.hashPrevious = none) :
    ∀ (events : List (EventForkChoice β)), IsBitcoinStack r.hashBlockBitcoin events →
      Inv r sha256 iDToken accept (historyBitcoin events).1 (historyBitcoin events).2
        (run r stateRoot sha256 iDToken accept installAt events) := by
  suffices h : ∀ (k : Nat) (events : List (EventForkChoice β)), events.length = k →
      IsBitcoinStack r.hashBlockBitcoin events →
      Inv r sha256 iDToken accept (historyBitcoin events).1 (historyBitcoin events).2
        (run r stateRoot sha256 iDToken accept installAt events) from
    fun events => h _ events rfl
  intro k
  induction k with
  | zero =>
    intro events hlen _
    have : events = [] := List.eq_nil_of_length_eq_zero hlen
    subst this
    exact inv_create stateRoot hRoot
  | succ k ih =>
    intro events hlen hv
    rcases List.eq_nil_or_concat events with rfl | ⟨l, e, rfl⟩
    · simp at hlen
    · rw [List.concat_eq_append] at hv hlen ⊢
      simp only [List.length_append, List.length_cons, List.length_nil] at hlen
      have hpre : IsBitcoinStack r.hashBlockBitcoin l := fun b ev a he => hv b ev (a ++ [e]) (by rw [he]; simp)
      have hlast := hv l e [] rfl
      have ihl := ih l (by omega) hpre
      have hrun : run r stateRoot sha256 iDToken accept installAt (l ++ [e]) =
          (run r stateRoot sha256 iDToken accept installAt l).handle sha256 iDToken accept installAt e := by
        simp [run, List.foldl_append]
      have hhist : historyBitcoin (l ++ [e]) = (stackNext (historyBitcoin l).1 e,
          max (historyBitcoin l).2 (stackNext (historyBitcoin l).1 e).length) := by
        simp [historyBitcoin, List.foldl_append]
      rw [hrun, hhist]
      exact inv_step hRoot ihl e hlast

theorem walk_accepts {n : NodeForkChoice β σ} {accept : σ → HeaderAnchored → β → Except String σ} :
    ∀ {state stateEnd : σ} {path : List HeaderAnchored} (reached : HeaderAnchored),
      Accepts n accept state path stateEnd → (validatePath.walk n accept reached state path).2.1 = stateEnd
  | _, _, [], _, h => by simp only [validatePath.walk]; exact h.symm
  | _, _, x :: _, _, ⟨block, stateNext, hf, ha, hr⟩ => by
    simp only [validatePath.walk, hf, ha]
    exact walk_accepts x hr

theorem invariant (headerRoot : HeaderAnchored) (stateRoot : σ) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (installAt : HeaderAnchored → σ) (events : List (EventForkChoice β))
    (hRoot : headerRoot.hashPrevious = none) (hEvents : IsBitcoinStack headerRoot.hashBlockBitcoin events) :
    let node := run headerRoot stateRoot sha256 iDToken accept installAt events
    (node.headers.map HeaderAnchored.hash).Nodup ∧
      (∀ header ∈ node.headers, header ≠ headerRoot →
        ∃ previous ∈ node.headers, header.hashPrevious = some previous.hash ∧ previous.height + 1 = header.height) ∧
      node.base ∈ node.headers ∧ node.tip ∈ node.headers ∧ node.base ∈ node.getAncestors node.tip := by
  intro node
  have hi : Inv headerRoot sha256 iDToken accept _ _ node := inv_run hRoot events hEvents
  have ⟨htip, A, path, _, hl, _⟩ := hi.validated
  refine ⟨hi.tree.unique, ?_, hi.validated.base_mem, htip, ?_⟩
  · intro h hh hr
    cases hp : h.hashPrevious with
    | none => exact absurd (hi.tree.rootOnly h hh hp) hr
    | some z =>
      have ⟨p, hpm, hph, hpe⟩ := hi.tree.linked h hh z hp
      exact ⟨p, hpm, by rw [hph], hpe⟩
  · rw [getAncestors_eq hi.tree htip, hl]
    simp

theorem tip_validated (headerRoot : HeaderAnchored) (stateRoot : σ) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (installAt : HeaderAnchored → σ) (events : List (EventForkChoice β))
    (hRoot : headerRoot.hashPrevious = none) (hEvents : IsBitcoinStack headerRoot.hashBlockBitcoin events) :
    let node := run headerRoot stateRoot sha256 iDToken accept installAt events
    node.tip ∈ node.headers ∧ ∃ path, node.getPathFromBase node.tip = some path ∧
      (node.base :: path).getLast? = some node.tip ∧ (∀ header ∈ path, header ∈ node.headers) ∧
      Accepts node accept node.stateBase path (node.computeStateTip accept) := by
  intro node
  have hi : Inv headerRoot sha256 iDToken accept _ _ node := inv_run hRoot events hEvents
  have ⟨htip, A, path, s, hl, hacc⟩ := hi.validated
  have hpath := getPathFromBase_of_lineage hi.tree htip hl
  have hstate : node.computeStateTip accept = s := by
    unfold computeStateTip
    rw [hpath]
    exact walk_accepts node.base hacc
  refine ⟨htip, path, hpath, ?_, fun x hx => lineage_sub node node.tip htip x (by rw [hl]; simp [hx]), hstate ▸ hacc⟩
  have e := List.dropLast_concat_getLast (List.cons_ne_nil node.base path)
  have ⟨A', hA'⟩ := lineage_last node node.tip
  have h2 : A' ++ [node.tip] = (A ++ (node.base :: path).dropLast) ++ [(node.base :: path).getLast (List.cons_ne_nil _ _)] := by
    rw [← hA', hl, List.append_assoc, e]
  have := (List.append_inj' h2 rfl).2
  simp only [List.cons.injEq, and_true] at this
  rw [← e, this]
  simp

theorem tip_longest (headerRoot : HeaderAnchored) (stateRoot : σ) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (installAt : HeaderAnchored → σ) (events : List (EventForkChoice β))
    (hRoot : headerRoot.hashPrevious = none) (hEvents : IsBitcoinStack headerRoot.hashBlockBitcoin events) :
    let node := run headerRoot stateRoot sha256 iDToken accept installAt events
    ∀ header ∈ node.headers, header.height > node.tip.height →
      node.getPathFromBase header = none ∨
        ∃ path, node.getPathFromBase header = some path ∧ ∃ step ∈ path, node.findBlock step = none := by
  intro node header hh hgt
  have hi : Inv headerRoot sha256 iDToken accept _ _ node := inv_run hRoot events hEvents
  cases hp : node.getPathFromBase header with
  | none => exact Or.inl rfl
  | some path => exact Or.inr ⟨path, rfl, hi.longest header hh hgt path hp⟩

theorem headers_anchored (headerRoot : HeaderAnchored) (stateRoot : σ) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (installAt : HeaderAnchored → σ) (events : List (EventForkChoice β))
    (hRoot : headerRoot.hashPrevious = none) (hEvents : IsBitcoinStack headerRoot.hashBlockBitcoin events) :
    let node := run headerRoot stateRoot sha256 iDToken accept installAt events
    ∀ header ∈ node.headers, header ≠ headerRoot →
      ∃ blockBitcoin ∈ stackBitcoin events, blockBitcoin.1 = header.hashBlockBitcoin ∧
        ∃ anchor ∈ drawAnchorsWinner sha256 blockBitcoin.1 blockBitcoin.2,
          anchor.iDToken = iDToken ∧ anchor.hashBlockReferenced = header.hash := by
  intro node
  exact (inv_run (stateRoot := stateRoot) (accept := accept) (installAt := installAt) (sha256 := sha256)
    (iDToken := iDToken) hRoot events hEvents).anchoring.anchored

theorem foldl_cutOff_blocks : ∀ (roots : List HeaderAnchored) (c : NodeForkChoice β σ), c.blocks = [] →
    (roots.foldl cutOff c).blocks = []
  | [], _, h => h
  | R :: roots, c, h => foldl_cutOff_blocks roots (c.cutOff R) (by
      show c.blocks.filter _ = []
      rw [h]
      rfl)

theorem resync_exactly (headerRoot : HeaderAnchored) (stateRoot : σ) (sha256 : ByteArray → ByteArray) (iDToken : ByteArray)
    (accept : σ → HeaderAnchored → β → Except String σ) (installAt : HeaderAnchored → σ) (events : List (EventForkChoice β))
    (hash : ByteArray) (anchors : List TXOutputTokenAnchor) (hRoot : headerRoot.hashPrevious = none)
    (hEvents : IsBitcoinStack headerRoot.hashBlockBitcoin (events ++ [.blockBitcoin hash anchors])) :
    let node := run headerRoot stateRoot sha256 iDToken accept installAt events
    let inserted := ((drawAnchorsWinner sha256 hash anchors).filter fun (anchor : TXOutputTokenAnchor) =>
      bytesEqual anchor.iDToken iDToken).foldl
        (fun (current : NodeForkChoice β σ) (anchor : TXOutputTokenAnchor) => current.insertHeaderPlaceholder hash anchor) node
    let nodeNext := run headerRoot stateRoot sha256 iDToken accept installAt (events ++ [.blockBitcoin hash anchors])
    (∀ tallest, findTallest inserted.headers inserted.preferenceResync = some tallest →
      node.tip.height + COUNT_MAX_BLOCKS_STORED < tallest.height →
        nodeNext.base ≠ node.base ∧ nodeNext.blocks = [] ∧ nodeNext.base ∈ inserted.getAncestors tallest ∧
        nodeNext.base.height = tallest.height - COUNT_MAX_BLOCKS_STORED ∧ nodeNext.stateBase = installAt nodeNext.base ∧
        nodeNext.tip = nodeNext.base) ∧
    ((¬∃ tallest, findTallest inserted.headers inserted.preferenceResync = some tallest ∧
      node.tip.height + COUNT_MAX_BLOCKS_STORED < tallest.height) →
        nodeNext.base = node.base ∧ nodeNext.stateBase = node.stateBase) := by
  intro node inserted nodeNext
  have hpre : IsBitcoinStack headerRoot.hashBlockBitcoin events := fun b ev a he =>
    hEvents b ev (a ++ [.blockBitcoin hash anchors]) (by rw [he]; simp)
  have hlast := hEvents events (.blockBitcoin hash anchors) [] rfl
  have hi : Inv headerRoot sha256 iDToken accept _ _ node := inv_run hRoot events hpre
  have ⟨h1, h2, h3, h4, h5, h6⟩ := inserted_spec (accept := accept) (anchors := anchors) hi.tree hi.anchoring hi.validated
    hlast.2 hlast.1
    ((drawAnchorsWinner sha256 hash anchors).filter fun (anchor : TXOutputTokenAnchor) => bytesEqual anchor.iDToken iDToken)
    (winners_le_one sha256 hash anchors iDToken)
    (fun a ha => by
      simp only [List.mem_filter, bytesEqual_eq, decide_eq_true_eq] at ha
      exact ha)
  have hnext : nodeNext = (inserted.resyncWhenBehindWindowStored installAt).updateTip accept := by
    show run headerRoot stateRoot sha256 iDToken accept installAt (events ++ [.blockBitcoin hash anchors]) = _
    simp only [run, List.foldl_append, List.foldl_cons, List.foldl_nil]
    rfl
  rcases resync_cases installAt h1 h3.1 with ⟨T, baseNew, hT, hgt, hbl, hbh, hanc, heq⟩ | ⟨hno, heq⟩
  · let c2 : NodeForkChoice β σ :=
      { inserted with blocks := [], base := baseNew, stateBase := installAt baseNew, tip := baseNew }
    have ⟨t2, _, v2⟩ := resync_spec (accept := accept) installAt hRoot h1 h2 h3
    rw [heq] at t2 v2
    have hlong : Longest c2 := by
      intro h hh hgt' path hp
      have ⟨A, hA⟩ := lineage_of_getPathFromBase t2 hh v2.base_mem hp
      cases path with
      | nil =>
        have ⟨A', hA'⟩ := lineage_last c2 h
        rw [hA'] at hA
        have := (List.append_inj' hA rfl).2
        simp only [List.cons.injEq, and_true] at this
        rw [this] at hgt'
        exact absurd hgt' (Nat.lt_irrefl _)
      | cons s _ => exact ⟨s, by simp, rfl⟩
    have hup : c2.updateTip accept = c2.dropForksDeep := by
      show updateTip.loop accept (c2.headers.length + 1) c2 = c2.dropForksDeep
      rw [loop_succ, candidates_nil_iff.mpr hlong]
      rfl
    have ⟨_, d1, d2, d3, _⟩ := dropForksDeep_spec t2 v2
    have hn : nodeNext = c2.dropForksDeep := by rw [hnext, heq]; exact hup
    refine ⟨fun tallest hT' hgtNode => ?_, fun hno' => absurd ⟨T, hT, by rw [← h4]; exact hgt⟩ hno'⟩
    rw [hT] at hT'
    cases hT'
    have hbase : nodeNext.base = baseNew := by rw [hn, d2]
    have ⟨htip, A, path, _, hl, _⟩ := hi.validated
    have hbh' := (lineage_height node node.tip node.base (by rw [hl]; simp)).1
    refine ⟨fun he => ?_, ?_, ?_, ?_, ?_, ?_⟩
    · rw [hbase] at he
      rw [← he, hbh] at hbh'
      omega
    · rw [hn]
      exact foldl_cutOff_blocks _ c2 rfl
    · rw [hbase]
      exact hanc
    · rw [hbase]
      exact hbh
    · rw [hbase, hn, d3]
    · rw [hbase, hn, d1]
  · refine ⟨fun tallest hT' hgt' => absurd ⟨tallest, hT', by rw [h4]; exact hgt'⟩ hno, fun _ => ?_⟩
    have ⟨_, _, _, hb, hsb⟩ := updateTip_spec h1 h3
    rw [hnext, heq]
    exact ⟨hb.trans h5, hsb.trans h6⟩

end NodeForkChoice

end BTokenModel
