From Coq Require Import List Arith Bool Lia.
Import ListNotations.
Set Implicit Arguments.

Inductive Label :=
| Builtin (tag : nat)
| Named (namespace name : list nat) (version : nat).

Inductive Identity := Root (label : Label) (arguments : list Identity).
Record Row := Node { header : Label; edges : list nat }.
Definition Table := list Row.
Definition fallback := Root (Builtin 0) [].
Definition deref (seen : list Identity) (index : nat) := nth index seen fallback.
Definition read_slot (slots : list nat) (index : nat) := nth index slots 0.
Definition meaning (seen : list Identity) (row : Row) :=
  Root (header row) (map (deref seen) (edges row)).
Definition decode (rows : Table) :=
  fold_left (fun seen row => seen ++ [meaning seen row]) rows [].
Definition below (rows : Table) := Forall (fun index => index < length rows).
Inductive Ordered : Table -> Prop :=
| empty_order : Ordered []
| append_order : forall rows row, Ordered rows -> below rows (edges row) ->
    Ordered (rows ++ [row]).

Lemma decode_append rows row :
  decode (rows ++ [row]) = decode rows ++ [meaning (decode rows) row].
Proof. unfold decode. now rewrite fold_left_app. Qed.

Lemma decode_length rows : length (decode rows) = length rows.
Proof.
  induction rows using rev_ind. reflexivity.
  rewrite decode_append, !length_app, IHrows. reflexivity.
Qed.

Lemma older rows extra slots : below rows slots ->
  map (deref (decode (rows ++ extra))) slots = map (deref (decode rows)) slots.
Proof.
  intro bounded. induction extra using rev_ind.
  - now rewrite app_nil_r.
  - rewrite app_assoc, decode_append. rewrite <- IHextra.
    apply map_ext_in. intros index member. unfold deref. apply app_nth1.
    rewrite decode_length, length_app. apply Forall_forall with (x := index) in bounded; auto. lia.
Qed.

Lemma widen rows extra slots : below rows slots -> below (rows ++ extra) slots.
Proof.
  unfold below. rewrite !Forall_forall. intros bounded index member.
  rewrite length_app. specialize (bounded index member). lia.
Qed.

Lemma row_semantics rows : Ordered rows -> forall row index,
  nth_error rows index = Some row ->
  below rows (edges row) /\ deref (decode rows) index = meaning (decode rows) row.
Proof.
  intro valid. induction valid as [|prefix current valid induction ready]; intros row index found.
  - destruct index; discriminate.
  - destruct (lt_dec index (length prefix)) as [past|new].
    + rewrite nth_error_app1 in found by assumption.
      destruct (induction row index found) as [bounded value]. split. now apply widen.
      unfold meaning at 1. rewrite older by assumption. rewrite decode_append.
      unfold deref at 1. rewrite app_nth1 by now rewrite decode_length. exact value.
    + rewrite nth_error_app2 in found by lia.
      destruct (index - length prefix) as [|offset] eqn:position.
      * inversion found; subst row. split. now apply widen.
        replace index with (length prefix) by lia. unfold meaning at 1. rewrite older by assumption.
        rewrite decode_append. unfold deref at 1. rewrite <- decode_length at 1. apply nth_middle.
      * destruct offset; discriminate.
Qed.

Definition row_eq : forall first second : Row, {first = second} + {first <> second}.
Proof. repeat decide equality. Defined.

Section Construction.
Variable hash : Row -> nat.

Definition key_equal (first second : Row) :=
  (hash first =? hash second) && (if row_eq first second then true else false).

Lemma key_spec first second : key_equal first second = true <-> first = second.
Proof.
  unfold key_equal. destruct (row_eq first second) as [same|different].
  - subst. now rewrite Nat.eqb_refl.
  - destruct (hash first =? hash second); simpl; intuition discriminate.
Qed.

Fixpoint lookup (rows : Table) (key : Row) : option nat :=
  match rows with
  | [] => None
  | current :: rest => if key_equal current key then Some 0 else option_map S (lookup rest key)
  end.

Lemma lookup_spec rows key :
  match lookup rows key with
  | Some index => nth_error rows index = Some key
  | None => ~ In key rows
  end.
Proof.
  induction rows as [|current rest induction]. simpl. auto.
  simpl. destruct (key_equal current key) eqn:hit.
  - apply key_spec in hit. now subst.
  - destruct (lookup rest key); simpl; auto. intros [same|member]; auto.
    apply key_spec in same. congruence.
Qed.

Definition Indexed (rows : Table) (entries : Row -> option nat) :=
  forall key index, entries key = Some index <-> nth_error rows index = Some key.

Lemma initial_index : Indexed [] (fun _ => None).
Proof. intros key index. destruct index; simpl; split; discriminate. Qed.

Theorem lookup_refinement rows entries : Indexed rows entries ->
  forall key, entries key = lookup rows key.
Proof.
  intros consistent key. pose proof (lookup_spec rows key) as specification.
  destruct (lookup rows key) as [index|].
  - now apply consistent.
  - destruct (entries key) as [index|] eqn:hit; auto.
    apply consistent in hit. apply nth_error_In in hit. contradiction.
Qed.

Definition put (entries : Row -> option nat) key index candidate :=
  if key_equal key candidate then Some index else entries candidate.

Theorem insertion_refinement rows entries key : Indexed rows entries -> entries key = None ->
  Indexed (rows ++ [key]) (put entries key (length rows)).
Proof.
  intros consistent absent candidate index. unfold put. unfold Indexed in consistent.
  destruct (lt_dec index (length rows)) as [past|new].
  - rewrite nth_error_app1 by assumption. rewrite <- consistent.
    destruct (key_equal key candidate) eqn:equal; [|reflexivity]. apply key_spec in equal. subst.
    rewrite absent. split; intro impossible. inversion impossible. lia. discriminate.
  - rewrite nth_error_app2 by lia. destruct (index - length rows) as [|offset] eqn:position.
    + simpl. replace index with (length rows) by lia.
      destruct (key_equal key candidate) eqn:equal.
      * apply key_spec in equal. now subst.
      * rewrite consistent. split.
        -- intro found.
           assert (out : nth_error rows (length rows) = None) by (apply nth_error_None; lia). congruence.
        -- intro same. inversion same; subst. rewrite (proj2 (key_spec candidate candidate) eq_refl) in equal. discriminate.
    + assert (out : nth_error rows index = None) by (apply nth_error_None; lia).
      destruct offset; simpl; destruct (key_equal key candidate); try rewrite consistent, out;
        split; intro impossible; try discriminate; inversion impossible; lia.
Qed.

Definition intern (rows : Table) (key : Row) :=
  match lookup rows key with
  | Some index => (rows, index)
  | None => (rows ++ [key], length rows)
  end.

Lemma intern_spec rows key : Ordered rows -> below rows (edges key) ->
  let '(result, index) := intern rows key in
  Ordered result /\ (exists extra, result = rows ++ extra) /\
  index < length result /\ deref (decode result) index = meaning (decode rows) key.
Proof.
  intros valid ready. unfold intern. pose proof (lookup_spec rows key) as found.
  destruct (lookup rows key) as [index|].
  - split. assumption. split. exists []. now rewrite app_nil_r. split.
    + apply nth_error_Some. congruence.
    + exact (proj2 (row_semantics valid index found)).
  - split. now constructor. split. now exists [key]. split.
    + rewrite length_app. simpl. lia.
    + rewrite decode_append. unfold deref at 1. rewrite <- decode_length at 1. apply nth_middle.
Qed.

Definition State := (Table * list nat)%type.
Definition relocate (state : State) (row : Row) : State :=
  let '(rows, slots) := state in
  let translated := Node (header row) (map (read_slot slots) (edges row)) in
  let '(result, index) := intern rows translated in (result, slots ++ [index]).

Definition correspondence (start : Table) (trees : list Identity) (state : State) :=
  let '(rows, slots) := state in
  Ordered rows /\ (exists extra, rows = start ++ extra) /\
  below rows slots /\ map (deref (decode rows)) slots = trees.

Lemma initial rows : Ordered rows -> correspondence rows [] (rows, []).
Proof.
  intro valid. split. assumption. split. exists []. now rewrite app_nil_r.
  split. constructor. reflexivity.
Qed.

Lemma extend start trees rows slots result index tree :
  correspondence start trees (rows, slots) -> Ordered result ->
  (exists extra, result = rows ++ extra) -> index < length result ->
  deref (decode result) index = tree ->
  correspondence start (trees ++ [tree]) (result, slots ++ [index]).
Proof.
  intros [valid [[prefix prior] [bounds images]]] final [extra changed] fits value.
  subst result. split. assumption. split. exists (prefix ++ extra). now rewrite prior, app_assoc.
  split. apply Forall_app. split. now apply widen. constructor; auto.
  rewrite map_app, older by assumption. simpl. now rewrite images, value.
Qed.

Lemma relocation start source row rows slots :
  correspondence start (decode source) (rows, slots) -> below source (edges row) ->
  correspondence start (decode (source ++ [row])) (relocate (rows, slots) row).
Proof.
  intros related ready. pose proof related as [valid [_ [bounds images]]].
  assert (size : length slots = length source).
  { rewrite <- decode_length, <- images, length_map. reflexivity. }
  assert (fits : forall index, In index (edges row) -> index < length slots).
  { intros index member. rewrite size. now apply Forall_forall with (x := index) in ready. }
  set (translated := Node (header row) (map (read_slot slots) (edges row))).
  assert (safe : below rows (edges translated)).
  { apply Forall_forall. intros target member. apply in_map_iff in member.
    destruct member as [index [<- member]]. apply Forall_forall with (x := read_slot slots index) in bounds.
    assumption. apply nth_In. auto. }
  assert (equal : meaning (decode rows) translated = meaning (decode source) row).
  { unfold translated, meaning. simpl. rewrite map_map, <- images. f_equal.
    apply map_ext_in. intros index member. unfold read_slot. symmetry.
    unfold deref at 1. rewrite (@nth_indep _ (map (deref (decode rows)) slots) index fallback
      (deref (decode rows) 0)) by (rewrite length_map; auto). apply map_nth. }
  rewrite decode_append. unfold relocate. fold translated.
  pose proof (intern_spec translated valid safe) as inserted.
  destruct (intern rows translated) as [result index].
  destruct inserted as [ordered [prefix [bounded value]]]. eapply extend; eauto. congruence.
Qed.

Definition merge rows source := fold_left relocate source (rows, []).

Definition Indexable rows := exists entries, Indexed rows entries.

Lemma intern_index rows key : Indexable rows -> Indexable (fst (intern rows key)).
Proof.
  intros [entries consistent]. unfold intern. rewrite <- (lookup_refinement consistent).
  destruct (entries key) eqn:result; simpl. now exists entries.
  exists (put entries key (length rows)). now apply insertion_refinement.
Qed.

Lemma relocation_index state row : Indexable (fst state) -> Indexable (fst (relocate state row)).
Proof.
  destruct state as [rows slots]. simpl. intro valid. unfold relocate.
  set (translated := Node (header row) (map (read_slot slots) (edges row))).
  pose proof (intern_index translated valid) as next. destruct (intern rows translated). exact next.
Qed.

Lemma fold_index {Item : Type} (step : State -> Item -> State) inputs state :
  (forall prior item, Indexable (fst prior) -> Indexable (fst (step prior item))) ->
  Indexable (fst state) -> Indexable (fst (fold_left step inputs state)).
Proof.
  intros preserves. revert state. induction inputs; intros state valid; simpl; auto.
Qed.

Lemma merge_spec rows source : Ordered rows -> Ordered source ->
  correspondence rows (decode source) (merge rows source).
Proof.
  intros valid ordered. induction ordered as [|prefix row ordered induction bounds].
  - now apply initial.
  - unfold merge in *. rewrite fold_left_app. simpl.
    destruct (fold_left relocate prefix (rows, [])) as [target slots]. now apply relocation.
Qed.

Definition root_value rows := last (decode rows) fallback.
Definition add_argument (state : State) (source : Table) : State :=
  let '(rows, roots) := state in
  let '(result, translation) := merge rows source in
  (result, roots ++ [last translation 0]).

Theorem whole_index children : Indexable (fst (fold_left add_argument children ([], []))).
Proof.
  apply fold_index.
  - intros [rows roots] child consistent. unfold add_argument, merge.
    pose proof (fold_index relocate child (rows, []) relocation_index consistent) as final.
    destruct (fold_left relocate child (rows, [])). exact final.
  - exists (fun _ => None). apply initial_index.
Qed.

Lemma last_image rows slots trees : below rows slots ->
  map (deref (decode rows)) slots = trees -> trees <> [] ->
  last slots 0 < length rows /\ deref (decode rows) (last slots 0) = last trees fallback.
Proof.
  intros bounds <- nonempty. destruct slots using rev_ind. contradiction.
  rewrite map_app. simpl map. rewrite !last_last. split; auto. apply Forall_app in bounds.
  destruct bounds as [_ tail]. now inversion tail.
Qed.

Definition accepted rows := Ordered rows /\ decode rows <> [].
Lemma argument_step start trees rows roots child :
  correspondence start trees (rows, roots) -> accepted child ->
  correspondence start (trees ++ [root_value child]) (add_argument (rows, roots) child).
Proof.
  intros related [ordered nonempty]. unfold add_argument.
  pose proof (merge_spec (proj1 related) ordered) as merged.
  destruct (merge rows child) as [result translation].
  destruct merged as [valid [prefix [bounds images]]].
  destruct (last_image bounds images nonempty) as [fits value]. now apply extend with (rows := rows).
Qed.

Lemma arguments_spec children : Forall accepted children ->
  correspondence [] (map root_value children) (fold_left add_argument children ([], [])).
Proof.
  induction children using rev_ind; intro valid.
  - apply initial. constructor.
  - apply Forall_app in valid. destruct valid as [prefix singleton]. specialize (IHchildren prefix).
    rewrite map_app, fold_left_app. simpl. destruct (fold_left add_argument children ([], [])) as [rows roots].
    apply argument_step. assumption. now inversion singleton.
Qed.

Definition build label children :=
  let '(rows, roots) := fold_left add_argument children ([], []) in rows ++ [Node label roots].

Theorem build_spec label children : Forall accepted children ->
  accepted (build label children) /\
  root_value (build label children) = Root label (map root_value children).
Proof.
  intro valid. pose proof (arguments_spec valid) as folded. unfold build.
  destruct (fold_left add_argument children ([], [])) as [rows roots].
  destruct folded as [ordered [_ [bounds images]]]. split.
  - split. now constructor. rewrite decode_append. intro impossible.
    apply app_eq_nil in impossible. intuition discriminate.
  - unfold root_value at 1. rewrite decode_append, last_last. unfold meaning. simpl. now rewrite images.
Qed.

Fixpoint canonical (identity : Identity) : Table :=
  match identity with Root label children => build label (map canonical children) end.

Theorem round_trip identity : accepted (canonical identity) /\ root_value (canonical identity) = identity.
Proof.
  revert identity. fix induction 1. intros [label children]. simpl.
  assert (all : Forall (fun child => accepted (canonical child) /\ root_value (canonical child) = child) children).
  { induction children as [|child rest hypotheses]. constructor. constructor. apply induction. assumption. }
  assert (valid : Forall accepted (map canonical children)).
  { rewrite Forall_map. eapply Forall_impl. 2: exact all. simpl. tauto. }
  destruct (build_spec label valid) as [ordered value]. split. assumption.
  rewrite value, map_map. f_equal. clear value ordered valid. induction all; simpl; auto.
  now rewrite (proj2 H), IHall.
Qed.

Theorem identity_iff first second : canonical first = canonical second <-> first = second.
Proof.
  split. intro equal. rewrite <- (proj2 (round_trip first)), <- (proj2 (round_trip second)). now rewrite equal.
  intro equal. now subst.
Qed.

Theorem hash_congruence (combine : nat -> Row -> nat) (finish : nat -> nat) seed first second :
  canonical first = canonical second ->
  finish (fold_left combine (canonical first) seed) = finish (fold_left combine (canonical second) seed).
Proof. intro equal. now rewrite equal. Qed.
End Construction.

Lemma key_independence first second left right :
  key_equal first left right = key_equal second left right.
Proof.
  destruct (key_equal first left right) eqn:left_result, (key_equal second left right) eqn:right_result;
    auto; [apply key_spec in left_result | apply key_spec in right_result]; subst;
    rewrite (proj2 (key_spec _ right right) eq_refl) in *; discriminate.
Qed.

Lemma lookup_independence first second rows key : lookup first rows key = lookup second rows key.
Proof.
  induction rows as [|current rest induction]. reflexivity.
  simpl. now rewrite (key_independence first second), induction.
Qed.

Lemma relocation_independence first second state row : relocate first state row = relocate second state row.
Proof.
  destruct state. unfold relocate, intern. now rewrite (lookup_independence first second).
Qed.

Lemma fold_independence {Input Accumulator : Type} (first second : Accumulator -> Input -> Accumulator)
    inputs start : (forall state value, first state value = second state value) ->
    fold_left first inputs start = fold_left second inputs start.
Proof.
  intro agree. revert start. induction inputs; intro start; simpl; auto. now rewrite agree, IHinputs.
Qed.

Lemma argument_independence first second state child :
  add_argument first state child = add_argument second state child.
Proof.
  destruct state. unfold add_argument, merge.
  now rewrite (fold_independence _ _ _ _ (relocation_independence first second)).
Qed.

Theorem seed_independence first second identity : canonical first identity = canonical second identity.
Proof.
  revert identity. fix induction 1. intros [label children]. simpl. unfold build.
  assert (agree : map (canonical first) children = map (canonical second) children).
  { induction children; simpl; auto. now rewrite induction, IHchildren. }
  now rewrite agree, (fold_independence _ _ _ _ (argument_independence first second)).
Qed.

Definition family identity :=
  match identity with Root (Builtin _) _ => true | Root (Named _ _ _) _ => false end.

Theorem public_identity first second left right :
  (family left = family right /\ canonical first left = canonical second right) <-> left = right.
Proof.
  rewrite (seed_independence first second left), identity_iff. intuition congruence.
Qed.

Print Assumptions key_spec.
Print Assumptions initial_index.
Print Assumptions lookup_refinement.
Print Assumptions insertion_refinement.
Print Assumptions whole_index.
Print Assumptions build_spec.
Print Assumptions round_trip.
Print Assumptions identity_iff.
Print Assumptions hash_congruence.
Print Assumptions seed_independence.
Print Assumptions public_identity.
