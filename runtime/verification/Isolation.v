From Coq Require Import List Arith Bool Lia.
Import ListNotations.
Set Implicit Arguments.

Definition Address := nat.
Definition Tag := nat.
Definition Mutable : Tag := 0.
Definition Graph := list (Tag * Tag).
Record Cell := Object { owner : Tag; slots : list Address; data : list nat }.
Definition Heap := Address -> option Cell.
Definition put (heap : Heap) (address : Address) (cell : Cell) : Heap :=
  fun probe => if probe =? address then Some cell else heap probe.
Definition Located (heap : Heap) (address : Address) (tag : Tag) :=
  exists cell, heap address = Some cell /\ owner cell = tag.
Definition Writable heap address := Located heap address Mutable.
Definition Immutable (heap : Heap) address :=
  exists cell, heap address = Some cell /\ owner cell <> Mutable.
Definition Edge (heap : Heap) (parent child : Address) :=
  exists cell, heap parent = Some cell /\ In child (slots cell).
Inductive Reach (heap : Heap) (root : Address) : Address -> Prop :=
| here : Reach heap root root
| follow : forall parent child, Reach heap root parent -> Edge heap parent child -> Reach heap root child.

Definition inside (region : list Tag) tag := existsb (Nat.eqb tag) region.
Definition closed (graph : Graph) (region : list Tag) :=
  forallb (fun edge => negb (inside region (fst edge)) || inside region (snd edge)) graph.
Definition allowed (graph : Graph) from_tag to_tag :=
  from_tag = Mutable \/ In (from_tag, to_tag) graph.
Definition Valid (graph : Graph) (heap : Heap) :=
  forall parent cell, heap parent = Some cell -> forall child, In child (slots cell) ->
    exists target, heap child = Some target /\ allowed graph (owner cell) (owner target).
Definition Admissible (graph : Graph) (heap : Heap) cell :=
  forall child, In child (slots cell) ->
    exists target, heap child = Some target /\ allowed graph (owner cell) (owner target).
Definition Frame (before after : Heap) :=
  forall address cell, before address = Some cell -> owner cell <> Mutable -> after address = Some cell.

Lemma put_same heap address cell : put heap address cell address = Some cell.
Proof. unfold put. now rewrite Nat.eqb_refl. Qed.
Lemma put_other heap address cell probe : probe <> address -> put heap address cell probe = heap probe.
Proof. intro different. unfold put. apply Nat.eqb_neq in different. now rewrite different. Qed.

Lemma region_member region tag : inside region tag = true <-> In tag region.
Proof.
  unfold inside. rewrite existsb_exists. split.
  - intros [item [member same]]. apply Nat.eqb_eq in same. congruence.
  - intro member. exists tag. now rewrite Nat.eqb_refl.
Qed.

Lemma preserves_edge graph region source target :
  closed graph region = true -> inside region Mutable = false ->
  inside region source = true -> allowed graph source target -> inside region target = true.
Proof.
  unfold closed. rewrite forallb_forall. intros all outside member [same|edge].
  - congruence.
  - specialize (all _ edge). simpl in all. now rewrite member in all.
Qed.

Theorem recursive_region graph region heap root tag :
  Valid graph heap -> closed graph region = true -> inside region Mutable = false ->
  inside region tag = true -> Located heap root tag ->
  forall address, Reach heap root address ->
  exists cell, heap address = Some cell /\ inside region (owner cell) = true.
Proof.
  intros valid safe outside initial [first [found same]] address path. induction path.
  - exists first. split; congruence.
  - destruct IHpath as [source [at_parent in_region]]. destruct H as [current [entry member]].
    rewrite entry in at_parent. inversion at_parent; subst current.
    destruct (valid _ _ entry _ member) as [target [at_child edge]]. exists target.
    split; [assumption|]. eapply preserves_edge; eauto.
Qed.

Theorem disjoint_mutable graph region heap root tag :
  Valid graph heap -> closed graph region = true -> inside region Mutable = false ->
  inside region tag = true -> Located heap root tag ->
  forall source address, Reach heap source address -> Writable heap address -> ~ Reach heap root address.
Proof.
  intros valid safe outside initial located source address _ [shared [entry mutable]] path.
  destruct (@recursive_region graph region heap root tag valid safe outside initial located address path) as [cell [found member]].
  rewrite entry in found. inversion found; subst. congruence.
Qed.

Theorem frozen_reach graph region heap root tag :
  Valid graph heap -> closed graph region = true -> inside region Mutable = false ->
  inside region tag = true -> Located heap root tag ->
  forall address, Reach heap root address -> Immutable heap address.
Proof.
  intros valid safe outside initial located address path.
  destruct (@recursive_region graph region heap root tag valid safe outside initial located address path) as [cell [entry member]].
  exists cell. split; congruence.
Qed.

Theorem source_write heap address replacement :
  Writable heap address -> Frame heap (put heap address replacement).
Proof.
  intros [old [entry mutable]] probe cell present fixed.
  destruct (Nat.eq_dec probe address) as [same|different].
  - subst. rewrite entry in present. inversion present. congruence.
  - now rewrite put_other.
Qed.

Theorem fresh_frame heap address cell : heap address = None -> Frame heap (put heap address cell).
Proof.
  intros fresh probe current entry _. destruct (Nat.eq_dec probe address); [congruence|now rewrite put_other].
Qed.

Theorem allocation graph heap address cell :
  Valid graph heap -> heap address = None -> Admissible graph heap cell ->
  Valid graph (put heap address cell).
Proof.
  intros valid fresh fits parent current entry child member.
  assert (old : exists target, heap child = Some target /\ allowed graph (owner current) (owner target)).
  { destruct (Nat.eq_dec parent address) as [same|different].
    - subst. rewrite put_same in entry. inversion entry; subst. now apply fits.
    - rewrite put_other in entry by assumption. eapply valid; eauto. }
  destruct old as [target [found edge]]. exists target. rewrite put_other; [auto|congruence].
Qed.

Definition empty : Heap := fun _ => None.
Theorem empty_valid graph : Valid graph empty.
Proof. intros parent cell found. discriminate. Qed.

Inductive Allocated (graph : Graph) : Heap -> Prop :=
| start : Allocated graph empty
| allocate : forall heap address cell, Allocated graph heap -> heap address = None ->
    Admissible graph heap cell -> Allocated graph (put heap address cell).

Theorem construction_heap graph heap : Allocated graph heap -> Valid graph heap.
Proof. intro trace. induction trace; [apply empty_valid|eapply allocation; eauto]. Qed.

Inductive Writes : Heap -> Heap -> Prop :=
| unchanged : forall heap, Writes heap heap
| change : forall before heap address replacement, Writes before heap -> Writable heap address ->
    Writes before (put heap address replacement)
| extend : forall before heap address cell, Writes before heap -> heap address = None ->
    Writes before (put heap address cell).

Theorem writes_frame before after : Writes before after -> Frame before after.
Proof.
  intro trace. induction trace; intros probe original present fixed.
  - assumption.
  - eapply source_write; eauto.
  - eapply fresh_frame; eauto.
Qed.

Theorem exact_cells before after root :
  (forall address, Reach before root address -> Immutable before address) ->
  Writes before after -> forall address, Reach before root address -> after address = before address.
Proof.
  intros sealed writes address path. destruct (sealed _ path) as [cell [present fixed]].
  rewrite present. eapply writes_frame; eauto.
Qed.

Theorem exact_reach before after root :
  (forall address, Reach before root address -> Immutable before address) ->
  Writes before after -> forall address, Reach after root address <-> Reach before root address.
Proof.
  intros sealed writes address. split; intro path; induction path; try constructor.
  - eapply follow; [eassumption|]. destruct H as [cell [found edge]]. exists cell.
    rewrite <- (exact_cells sealed writes IHpath). auto.
  - eapply follow; [eassumption|]. destruct H as [cell [found edge]]. exists cell.
    rewrite (exact_cells sealed writes path). auto.
Qed.

Definition frozen_copy heap address tag source := put heap address (Object tag (slots source) (data source)).

Theorem freeze_collection graph heap input source address tag :
  Valid graph heap -> heap input = Some source -> heap address = None -> tag <> Mutable ->
  Admissible graph heap (Object tag (slots source) (data source)) ->
  let result := frozen_copy heap address tag source in
  Valid graph result /\ Frame heap result /\ address <> input /\
  result address = Some (Object tag (slots source) (data source)) /\ Immutable result address.
Proof.
  intros valid found fresh immutable checked. cbn. unfold frozen_copy.
  split; [now apply allocation|]. split; [now apply fresh_frame|]. split; [congruence|].
  split; [apply put_same|]. eexists. split; [apply put_same|assumption].
Qed.

Definition returned heap address source := put heap address (Object Mutable (slots source) (data source)).

Theorem public_copy heap input source address :
  heap input = Some source -> heap address = None ->
  (forall child, In child (slots source) -> forall target, Reach heap child target -> Immutable heap target) ->
  let result := returned heap address source in
  address <> input /\ Frame heap result /\ Writable result address /\
  result address = Some (Object Mutable (slots source) (data source)) /\
  forall target, Reach result address target -> Writable result target -> target = address.
Proof.
  intros present fresh sealed result. assert (entry : result address = Some (Object Mutable (slots source) (data source))).
  { unfold result, returned. apply put_same. }
  assert (frame : Frame heap result) by (unfold result, returned; now apply fresh_frame).
  split; [congruence|]. split; [assumption|]. split; [eexists; split; [eassumption|reflexivity]|].
  split; [assumption|]. intros target path.
  assert (trace : target = address \/ exists child, In child (slots source) /\ Reach heap child target).
  { induction path as [|parent child step induction edge].
    - now left.
    - destruct edge as [node [found member]]. right. destruct induction as [same|[first [in_source old]]].
      + subst parent. rewrite entry in found. inversion found; subst. exists child. split; [assumption|constructor].
      + destruct (sealed _ in_source _ old) as [original [at_parent immutable]].
        rewrite (frame _ _ at_parent immutable) in found. inversion found; subst.
        exists first. split; auto. eapply follow; eauto. now exists node. }
  destruct trace as [same|[first [member old]]]; [auto|].
  destruct (sealed _ member _ old) as [original [found fixed]]. intros [alias [current mutable]].
  rewrite (frame _ _ found fixed) in current. inversion current; subst. congruence.
Qed.

Theorem query_write heap address source changed :
  heap address = None -> forall probe cell, heap probe = Some cell ->
  put (returned heap address source) address changed probe = Some cell.
Proof.
  intros fresh probe cell entry. unfold returned. rewrite !put_other; congruence.
Qed.

Theorem nested_queries heap first second source nested :
  heap first = None -> returned heap first source second = None ->
  first <> second /\ returned (returned heap first source) second nested first =
    Some (Object Mutable (slots source) (data source)).
Proof.
  unfold returned. intros _ fresh. assert (different : first <> second).
  { intro same. subst. rewrite put_same in fresh. discriminate. }
  split; [assumption|]. rewrite put_other by assumption. apply put_same.
Qed.

Theorem stable_publication graph region heap root tag :
  Valid graph heap -> closed graph region = true -> inside region Mutable = false ->
  inside region tag = true -> Located heap root tag ->
  (forall source address, Reach heap source address -> Writable heap address -> ~ Reach heap root address) /\
  (forall after, Writes heap after -> forall address,
    (Reach after root address <-> Reach heap root address) /\
    (Reach heap root address -> after address = heap address)).
Proof.
  intros valid closed_graph outside member located.
  split; [eapply disjoint_mutable; eauto|].
  pose proof (@frozen_reach graph region heap root tag valid closed_graph outside member located) as fixed.
  intros after trace address. split; [apply exact_reach|apply exact_cells]; auto.
Qed.

Theorem copy_from_reachable graph region heap root tag input source address :
  Valid graph heap -> closed graph region = true -> inside region Mutable = false ->
  inside region tag = true -> Located heap root tag -> Reach heap root input ->
  heap input = Some source -> heap address = None ->
  let result := returned heap address source in
  address <> input /\ Frame heap result /\ Writable result address /\
  result address = Some (Object Mutable (slots source) (data source)) /\
  forall target, Reach result address target -> Writable result target -> target = address.
Proof.
  intros valid safe outside first located parent entry fresh. apply public_copy; auto.
  intros child member target path. eapply (@frozen_reach graph region heap root tag); eauto.
  induction path as [|current next reach induction edge].
  - eapply follow; [eassumption|]. now exists source.
  - eapply follow; eauto.
Qed.

Print Assumptions recursive_region.
Print Assumptions disjoint_mutable.
Print Assumptions frozen_reach.
Print Assumptions source_write.
Print Assumptions fresh_frame.
Print Assumptions allocation.
Print Assumptions empty_valid.
Print Assumptions construction_heap.
Print Assumptions writes_frame.
Print Assumptions exact_cells.
Print Assumptions exact_reach.
Print Assumptions freeze_collection.
Print Assumptions public_copy.
Print Assumptions query_write.
Print Assumptions nested_queries.
Print Assumptions stable_publication.
Print Assumptions copy_from_reachable.
