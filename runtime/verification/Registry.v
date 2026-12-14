From Coq Require Import List Arith Bool Lia.
Import ListNotations.
Set Implicit Arguments.

Section Registration.
Context {Ref Key Desc Shape : Type}.
Variable ref_eq : forall first second : Ref, {first = second} + {first <> second}.
Variable key_eq : forall first second : Key, {first = second} + {first <> second}.
Variable desc_eq : forall first second : Desc, {first = second} + {first <> second}.
Variable shape_eq : forall first second : Shape, {first = second} + {first <> second}.
Variable identity : Desc -> Ref.
Variable key : Ref -> option Key.
Variable shape : Desc -> Shape.
Variable arity : Desc -> nat.
Variable references : Desc -> list Ref.
Variable node_limit edge_limit batch_limit : nat.

Record Registration := {
  roots : Ref -> option Desc;
  heads : Key -> option Desc;
  nodes : nat;
  edges : nat
}.

Definition empty := Build_Registration (fun _ => None) (fun _ => None) 0 0.
Definition bounded state := nodes state <= node_limit /\ edges state <= edge_limit.
Definition matches accepted incoming :=
  arity accepted = arity incoming /\ shape accepted = shape incoming.
Definition consistent state := forall name member, roots state name = Some member ->
  identity member = name /\ exists declaration representative,
    key name = Some declaration /\ heads state declaration = Some representative /\
    matches representative member.
Definition compatible state declaration incoming :=
  match heads state declaration with
  | None => true
  | Some accepted => if Nat.eq_dec (arity accepted) (arity incoming)
      then if shape_eq (shape accepted) (shape incoming) then true else false
      else false
  end.
Definition insert state declaration incoming :=
  Build_Registration
    (fun name => if ref_eq name (identity incoming) then Some incoming else roots state name)
    (fun name => if key_eq name declaration then Some incoming else heads state name)
    (S (nodes state)) (edges state + length (references incoming)).
Definition stage_one state incoming :=
  match key (identity incoming) with
  | None => None
  | Some declaration =>
      match roots state (identity incoming) with
      | Some old => if desc_eq old incoming then Some state else None
      | None => if compatible state declaration incoming &&
          (S (nodes state) <=? node_limit) &&
          (edges state + length (references incoming) <=? edge_limit)
        then Some (insert state declaration incoming) else None
      end
  end.
Definition stage pending batch := fold_left
  (fun previous incoming => match previous with
   | Some state => stage_one state incoming | None => None end) batch pending.

Lemma initial : bounded empty /\ consistent empty.
Proof. split. unfold bounded, empty; simpl; lia. intros name member entry. discriminate. Qed.

Lemma compatibility state declaration incoming accepted :
  heads state declaration = Some accepted ->
  (compatible state declaration incoming = true <-> matches accepted incoming).
Proof.
  intro entry. unfold compatible, matches. rewrite entry.
  destruct (Nat.eq_dec (arity accepted) (arity incoming)), (shape_eq (shape accepted) (shape incoming)); intuition congruence.
Qed.

Lemma inserted state incoming declaration :
  consistent state -> key (identity incoming) = Some declaration ->
  compatible state declaration incoming = true -> consistent (insert state declaration incoming).
Proof.
  intros valid named allowed name member entry. simpl in entry.
  destruct (ref_eq name (identity incoming)) as [equal | different].
  - inversion entry; subst name member. split; [reflexivity|]. exists declaration, incoming.
    simpl. destruct (key_eq declaration declaration); [unfold matches; auto|congruence].
  - specialize (valid name member entry) as [same [old [head [present [stored agreement]]]]].
    split; [assumption|]. exists old. simpl. destruct (key_eq old declaration) as [equal|different_key].
    + subst old. exists incoming. apply (compatibility _ _ _ stored) in allowed.
      unfold matches in *. intuition congruence.
    + exists head. auto.
Qed.

Definition extends prior next := forall name accepted,
  roots prior name = Some accepted -> roots next name = Some accepted.
Definition contains state incoming := roots state (identity incoming) = Some incoming.
Lemma duplicate_is_kept state incoming declaration :
  key (identity incoming) = Some declaration -> contains state incoming ->
  stage_one state incoming = Some state.
Proof.
  intros named entry. unfold stage_one, contains in *. rewrite named, entry.
  destruct (desc_eq incoming incoming); [reflexivity|congruence].
Qed.
Lemma stage_step state incoming next : bounded state -> consistent state ->
  stage_one state incoming = Some next ->
  bounded next /\ consistent next /\ extends state next /\ contains next incoming.
Proof.
  intros budget valid. unfold stage_one.
  destruct (key (identity incoming)) as [declaration|] eqn:named; [|discriminate].
  destruct (roots state (identity incoming)) as [accepted|] eqn:entry.
  - destruct (desc_eq accepted incoming); [|discriminate]. intro result. inversion result; subst.
    unfold extends, contains; auto.
  - destruct (_ && _) eqn:admitted; [|discriminate].
    rewrite !andb_true_iff, !Nat.leb_le in admitted.
    intro result. inversion result; subst. split; [unfold bounded; simpl; tauto|].
    split; [apply inserted; tauto|]. split.
    + intros name old prior. simpl. destruct (ref_eq name (identity incoming)); congruence.
    + unfold contains. simpl. destruct (ref_eq (identity incoming) (identity incoming)); congruence.
Qed.

Lemma failed_suffix batch : stage None batch = None.
Proof. induction batch; auto. Qed.

Theorem batch_prefix batch state next : bounded state -> consistent state ->
  stage (Some state) batch = Some next ->
  bounded next /\ consistent next /\ extends state next /\ Forall (contains next) batch.
Proof.
  revert state. induction batch as [|incoming rest induction]; intros state budget valid result.
  - simpl in result. inversion result; subst. unfold extends; auto.
  - change (stage (stage_one state incoming) rest = Some next) in result.
    destruct (stage_one state incoming) as [middle|] eqn:step; [|rewrite failed_suffix in result; discriminate].
    destruct (stage_step incoming budget valid step) as [safe [consistent_mid [keep includes]]].
    destruct (induction middle safe consistent_mid result) as [final [valid_next [later contained]]].
    split; [assumption|]. split; [assumption|]. split.
    + intros name old entry. apply later, keep, entry.
    + constructor; [apply later, includes|assumption].
Qed.

Theorem repeat_batch batch state : consistent state -> Forall (contains state) batch ->
  stage (Some state) batch = Some state.
Proof.
  intros valid observed. induction observed as [|incoming rest entry tail induction]; [reflexivity|].
  change (stage (stage_one state incoming) rest = Some state).
  destruct (valid _ _ entry) as [_ [declaration [head [named _]]]].
  rewrite (duplicate_is_kept named entry). assumption.
Qed.

Theorem conflict state incoming accepted rest : roots state (identity incoming) = Some accepted ->
  accepted <> incoming -> stage (Some state) (incoming :: rest) = None.
Proof.
  intros entry different. change (stage (stage_one state incoming) rest = None).
  unfold stage_one. destruct (key (identity incoming)); [rewrite entry; destruct (desc_eq accepted incoming); [congruence|]|]; apply failed_suffix.
Qed.

Theorem declaration_conflict state incoming declaration accepted rest :
  key (identity incoming) = Some declaration -> roots state (identity incoming) = None ->
  heads state declaration = Some accepted -> ~ matches accepted incoming ->
  stage (Some state) (incoming :: rest) = None.
Proof.
  intros named fresh present different. change (stage (stage_one state incoming) rest = None).
  unfold stage_one. rewrite named, fresh. destruct (compatible state declaration incoming) eqn:allowed.
  - apply (compatibility _ _ _ present) in allowed. contradiction.
  - apply failed_suffix.
Qed.

Theorem rejection_prefix prefix suffix state pending :
  stage (Some state) prefix = Some pending -> stage (Some pending) suffix = None ->
  stage (Some state) (prefix ++ suffix) = None.
Proof. unfold stage. intros accepted rejected. rewrite fold_left_app, accepted. assumption. Qed.

Inductive Builder := Open (accepted : Registration) | Frozen.
Definition publish prior staged := match prior, staged with
  | Open _, Some next => Open next | _, _ => prior end.
Definition add prior batch := match prior with
  | Frozen => Frozen
  | Open state => if length batch <=? batch_limit then publish prior (stage (Some state) batch) else prior
  end.
Definition seal (prior : Builder) (success : bool) := if success then Frozen else prior.
Definition write (heap : nat -> Builder) address result probe :=
  if Nat.eq_dec probe address then result else heap probe.

Theorem rollback state batch : stage (Some state) batch = None -> add (Open state) batch = Open state.
Proof. intro failure. unfold add. rewrite failure. destruct (length batch <=? batch_limit); reflexivity. Qed.

Theorem publish_success state batch next : length batch <= batch_limit ->
  stage (Some state) batch = Some next -> add (Open state) batch = Open next.
Proof. intros admitted success. unfold add. rewrite (proj2 (Nat.leb_le _ _) admitted), success. reflexivity. Qed.

Theorem retry state batch : bounded state -> consistent state ->
  add (add (Open state) batch) batch = add (Open state) batch.
Proof.
  intros budget valid. unfold add. destruct (length batch <=? batch_limit) eqn:within.
  - destruct (stage (Some state) batch) as [next|] eqn:result; cbn [publish].
    + destruct (batch_prefix batch budget valid result) as [_ [valid_next [_ members]]].
      rewrite (repeat_batch valid_next members). reflexivity.
    + rewrite result. reflexivity.
  - reflexivity.
Qed.

Theorem alias_visible heap address alias result : alias = address -> write heap address result alias = result.
Proof. unfold write. destruct (Nat.eq_dec alias address); congruence. Qed.
Theorem unrelated heap address probe result : probe <> address -> write heap address result probe = heap probe.
Proof. unfold write. destruct (Nat.eq_dec probe address); congruence. Qed.
Theorem freeze_lifecycle prior batch : seal prior false = prior /\ seal prior true = Frozen /\
  add Frozen batch = Frozen /\ (forall success, seal Frozen success = Frozen).
Proof.
  split; [reflexivity|]. split; [reflexivity|]. split; [reflexivity|].
  intros success; destruct success; reflexivity.
Qed.
End Registration.

Section Graph.
Context {Ref : Type}.
Variable named : Ref -> bool.
Variable outgoing : Ref -> list Ref.
Variable seeds : list Ref.
Variable node_limit edge_limit : nat.

Definition selected (_done : list Ref) (owner : Ref) := owner.
Definition charged (refs : list Ref) := length refs.

Inductive reachable : Ref -> Prop :=
  | original name : In name seeds -> reachable name
  | follows owner target : reachable owner -> In target (outgoing owner) -> reachable target.

Inductive visit : list Ref -> list Ref -> list Ref -> Prop :=
  | no_edges queue : visit queue [] []
  | reuse queue target rest added :
      In target queue -> visit queue rest added -> visit queue (target :: rest) added
  | discover queue target rest added :
      ~ In target queue -> named target = false -> visit (queue ++ [target]) rest added ->
      visit queue (target :: rest) (target :: added).

Lemma visit_spec queue refs added : visit queue refs added ->
  incl refs (queue ++ added) /\ incl added refs /\ Forall (fun name => named name = false) added /\
  (NoDup queue -> NoDup (queue ++ added)).
Proof.
  intro trace. induction trace as [queue|queue target rest added known next induction|
    queue target rest added absent builtin next induction].
  - rewrite app_nil_r. split; [apply incl_nil_l|]. auto using incl_refl.
  - destruct induction as [covered [generated [allowed unique]]].
    split; [apply incl_cons; [apply in_or_app; auto|assumption]|].
    split; [apply incl_tl; assumption|auto].
  - destruct induction as [covered [generated [allowed unique]]].
    rewrite <- app_assoc in covered, unique. simpl in covered, unique.
    split; [apply incl_cons; [apply in_or_app; right; simpl; auto|assumption]|].
    split; [apply incl_cons; [simpl; auto|apply incl_tl; assumption]|].
    split; [constructor; assumption|]. intro prior. apply unique.
    apply NoDup_app. repeat split; auto. constructor; [simpl; tauto|constructor].
    intros name existing singleton. simpl in singleton. intuition congruence.
Qed.

Definition weight (queue : list Ref) := length (flat_map outgoing queue).
Lemma charge done owner : weight (done ++ [owner]) = weight done + length (outgoing owner).
Proof. unfold weight. rewrite flat_map_app, length_app. simpl. now rewrite app_nil_r. Qed.

Definition follows_processed done queue := forall owner, In owner done -> incl (outgoing owner) queue.
Definition invariant done pending used :=
  let queue := done ++ pending in
  incl seeds queue /\ NoDup queue /\ Forall reachable queue /\
  (forall name, In name queue -> named name = true -> In name seeds) /\
  follows_processed done queue /\ used = weight done /\
  length queue <= node_limit /\ used <= edge_limit.

Lemma seed_invariant : NoDup seeds -> length seeds <= node_limit -> invariant [] seeds 0.
Proof.
  intros unique budget. unfold invariant, follows_processed. simpl.
  repeat split; auto using incl_refl, Nat.le_0_l. apply Forall_forall. intros name entry. now constructor.
  intros owner impossible. contradiction.
Qed.

Lemma advance done owner pending used added :
  invariant done (owner :: pending) used -> visit (done ++ owner :: pending) (outgoing owner) added ->
  length ((done ++ owner :: pending) ++ added) <= node_limit ->
  used + length (outgoing owner) <= edge_limit ->
  invariant (done ++ [owner]) (pending ++ added) (used + length (outgoing owner)).
Proof.
  intros prior trace nodes_ok edges_ok. unfold invariant in *.
  destruct prior as [seeded [unique [known [allowed [covered [cost [prior_nodes prior_edges]]]]]]].
  destruct (visit_spec trace) as [mapped [generated [builtin distinct]]].
  rewrite <- app_assoc. simpl. change (done ++ owner :: pending ++ added) with (done ++ (owner :: pending) ++ added).
  rewrite app_assoc. split; [apply incl_appl; assumption|].
  split; [apply distinct; assumption|]. split.
  - apply Forall_app. split; [assumption|]. apply Forall_forall. intros name entry.
    apply (follows (owner := owner)); [rewrite Forall_forall in known; apply known; apply in_or_app; right; simpl; auto|].
    apply generated, entry.
  - split.
    + intros name member is_named. apply in_app_or in member. destruct member as [prior|fresh].
      * apply allowed; assumption.
      * rewrite Forall_forall in builtin. specialize (builtin name fresh). congruence.
    + split.
      * intros name entry. apply in_app_or in entry. destruct entry as [earlier|current].
        -- apply incl_appl. apply covered, earlier.
        -- simpl in current. destruct current as [equal|impossible]; [subst; assumption|contradiction].
      * rewrite charge, <- cost. auto.
Qed.

Inductive drain : list Ref -> list Ref -> nat -> list Ref -> nat -> Prop :=
  | drained done used : drain done [] used done used
  | process done owner pending used added result total :
      visit (done ++ owner :: pending) (outgoing (selected done owner)) added ->
      length ((done ++ owner :: pending) ++ added) <= node_limit ->
      used + charged (outgoing (selected done owner)) <= edge_limit ->
      drain (done ++ [owner]) (pending ++ added) (used + charged (outgoing (selected done owner))) result total ->
      drain done (owner :: pending) used result total.

Theorem decreasing done owner pending used : invariant done (owner :: pending) used ->
  node_limit - length (done ++ [owner]) < node_limit - length done.
Proof.
  unfold invariant. rewrite !length_app. simpl. intuition lia.
Qed.

Theorem drained_invariant done pending used result total : drain done pending used result total ->
  invariant done pending used -> invariant result [] total.
Proof.
  intros trace. induction trace; [auto|]. intro prior. apply IHtrace. eapply advance; eassumption.
Qed.

Theorem exact_closure result total : NoDup seeds -> length seeds <= node_limit ->
  drain [] seeds 0 result total ->
  (forall name, In name result <-> reachable name) /\ NoDup result /\
  (forall name, In name result -> named name = true -> In name seeds) /\
  total = weight result /\ length result <= node_limit /\ total <= edge_limit.
Proof.
  intros unique budget trace. pose proof (drained_invariant trace (seed_invariant unique budget)) as valid.
  unfold invariant in valid. rewrite app_nil_r in valid.
  destruct valid as [seeded [distinct [known [allowed [closed costs]]]]].
  split; [|tauto]. intro name. split; [rewrite Forall_forall in known; auto|].
  intro path. induction path as [name entry|owner target path owner_present edge].
  - apply seeded, entry.
  - apply (closed owner owner_present), edge.
Qed.

Theorem missing_named target : NoDup seeds -> length seeds <= node_limit ->
  reachable target -> named target = true -> ~ In target seeds ->
  forall result total, ~ drain [] seeds 0 result total.
Proof.
  intros unique budget path is_named missing result total trace.
  destruct (exact_closure unique budget trace) as [members [_ [allowed _]]].
  apply missing, allowed; [apply members, path|assumption].
Qed.
End Graph.

Print Assumptions initial.
Print Assumptions batch_prefix.
Print Assumptions repeat_batch.
Print Assumptions conflict.
Print Assumptions declaration_conflict.
Print Assumptions rejection_prefix.
Print Assumptions rollback.
Print Assumptions publish_success.
Print Assumptions retry.
Print Assumptions alias_visible.
Print Assumptions unrelated.
Print Assumptions freeze_lifecycle.
Print Assumptions visit_spec.
Print Assumptions advance.
Print Assumptions decreasing.
Print Assumptions exact_closure.
Print Assumptions missing_named.
