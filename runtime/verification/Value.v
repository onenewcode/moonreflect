From Coq Require Import List Arith Bool Lia.
Import ListNotations.
Set Implicit Arguments.

Definition Ref := nat.
Definition Fields := list (nat * Ref).
Inductive Payload := UnitCase | TupleCase (types : list Ref) | NamedCase (fields : Fields).
Inductive Descriptor :=
| ScalarDesc (tag : nat)
| StructDesc (fields : Fields)
| EnumDesc (cases : list (nat * Payload))
| ArrayDesc (element : Ref)
| OptionDesc (element : Ref)
| ResultDesc (success failure : Ref).
Inductive Shape :=
| Scalar (tag : nat)
| RecordFields (ids : list nat)
| EnumUnit (id : nat)
| TupleItems (id : nat)
| NamedFields (id : nat) (ids : list nat)
| Elements | OptionNone | OptionSome | ResultOk | ResultErr.

Inductive Tree := Value (identity : Ref) (payload : Shape) (children : list Tree)
                        (node_count depth : nat).
Definition identity tree := match tree with Value name _ _ _ _ => name end.
Definition count tree := match tree with Value _ _ _ nodes _ => nodes end.
Definition depth tree := match tree with Value _ _ _ _ height => height end.
Definition total children := fold_right (fun child used => count child + used) 0 children.
Definition height children := fold_right (fun child prior => Nat.max (S (depth child)) prior) 0 children.

Fixpoint select_case (key : nat) (cases : list (nat * Payload)) :=
  match cases with
  | [] => None
  | (id, payload) :: rest => if id =? key then Some payload else select_case key rest
  end.

Definition project_fields (fields : Fields) (ids : list nat) :=
  if list_eq_dec Nat.eq_dec ids (map fst fields) then Some (map snd fields) else None.

Definition project (desc : Descriptor) (shape : Shape) (size : nat) : option (list Ref) :=
  match desc, shape with
  | ScalarDesc tag, Scalar actual => if tag =? actual then Some [] else None
  | StructDesc fields, RecordFields ids => project_fields fields ids
  | EnumDesc cases, EnumUnit id =>
      match select_case id cases with Some UnitCase => Some [] | _ => None end
  | EnumDesc cases, TupleItems id =>
      match select_case id cases with Some (TupleCase types) => Some types | _ => None end
  | EnumDesc cases, NamedFields id ids =>
      match select_case id cases with Some (NamedCase fields) => project_fields fields ids | _ => None end
  | ArrayDesc element, Elements => Some (repeat element size)
  | OptionDesc _, OptionNone => Some []
  | OptionDesc element, OptionSome => Some [element]
  | ResultDesc success _, ResultOk => Some [success]
  | ResultDesc _ failure, ResultErr => Some [failure]
  | _, _ => None
  end.

Inductive Fits : Descriptor -> Shape -> list Ref -> Prop :=
| fits_scalar : forall tag, Fits (ScalarDesc tag) (Scalar tag) []
| fits_record : forall fields, Fits (StructDesc fields) (RecordFields (map fst fields)) (map snd fields)
| fits_unit : forall cases id, select_case id cases = Some UnitCase -> Fits (EnumDesc cases) (EnumUnit id) []
| fits_tuple : forall cases id types, select_case id cases = Some (TupleCase types) ->
    Fits (EnumDesc cases) (TupleItems id) types
| fits_named : forall cases id fields, select_case id cases = Some (NamedCase fields) ->
    Fits (EnumDesc cases) (NamedFields id (map fst fields)) (map snd fields)
| fits_array : forall element size, Fits (ArrayDesc element) Elements (repeat element size)
| fits_none : forall element, Fits (OptionDesc element) OptionNone []
| fits_some : forall element, Fits (OptionDesc element) OptionSome [element]
| fits_ok : forall success failure, Fits (ResultDesc success failure) ResultOk [success]
| fits_err : forall success failure, Fits (ResultDesc success failure) ResultErr [failure].

Theorem projection_sound desc shape size types :
  project desc shape size = Some types -> Fits desc shape types.
Proof.
  destruct desc, shape; simpl; try discriminate; unfold project_fields;
    repeat match goal with
      | |- context [select_case ?key ?cases] => destruct (select_case key cases) as [[|types'|fields']|] eqn:selected
      | |- context [if ?guard then _ else _] => destruct guard eqn:decision
      | |- context [project_fields _ _] => unfold project_fields
    end; try discriminate; intro equal; inversion equal; subst;
    try (apply Nat.eqb_eq in decision; subst); try constructor; eauto.
Qed.

Theorem projection_complete desc shape types : Fits desc shape types ->
  project desc shape (length types) = Some types.
Proof.
  intro fits. destruct fits; simpl; try rewrite Nat.eqb_refl; try rewrite H;
    try rewrite repeat_length; unfold project_fields; try reflexivity;
    destruct (list_eq_dec Nat.eq_dec _ _); congruence.
Qed.

Inductive Produced : Tree -> Prop :=
| produced : forall name shape children nodes maximum desc,
    project desc shape (length children) = Some (map identity children) ->
    Forall Produced children -> nodes = S (total children) -> maximum = height children ->
    Produced (Value name shape children nodes maximum).

Fixpoint logical_nodes tree :=
  match tree with Value _ _ children _ _ =>
    S (fold_right (fun child prior => logical_nodes child + prior) 0 children) end.
Fixpoint logical_depth tree :=
  match tree with Value _ _ children _ _ =>
    fold_right (fun child prior => Nat.max (S (logical_depth child)) prior) 0 children end.

Theorem cache_exact tree : Produced tree -> count tree = logical_nodes tree /\ depth tree = logical_depth tree.
Proof.
  revert tree. fix induction 1. intros [name shape children nodes maximum] built.
  inversion built as [actual kind items amount tallest descriptor valid constructed size high]; subst.
  simpl. unfold total, height. clear valid built. induction children as [|child rest hypotheses].
  - now simpl.
  - inversion constructed as [|first tail item remaining]; subst. specialize (hypotheses remaining).
    destruct (induction child item) as [sum depth_equal]. cbn [fold_right]. rewrite sum, depth_equal.
    destruct hypotheses as [prior peak]. injection prior as prior. now rewrite prior, peak.
Qed.

Theorem construction_exact name shape children nodes maximum : Produced (Value name shape children nodes maximum) ->
  exists descriptor, Fits descriptor shape (map identity children) /\ Forall Produced children.
Proof.
  intro built. inversion built; subst. eexists. split; [eapply projection_sound | ]; eauto.
Qed.

Theorem child_smaller name shape children nodes maximum child :
  Produced (Value name shape children nodes maximum) -> In child children -> count child < nodes.
Proof.
  intros built member. inversion built; subst. clear -member.
  induction children as [|first rest induction]. contradiction. simpl in *. destruct member as [<-|member].
  - lia.
  - specialize (induction member). lia.
Qed.

Inductive Error := WrongShape | WrongIdentity (position : nat) | Excess (position : nat).
Inductive Check := Rejected (error : Error) | Complete (nodes maximum : nat).
Section Factory.
Variables max_nodes max_depth : nat.

Fixpoint check_children (expected : list Ref) (children : list Tree) (position used peak : nat) :=
  match expected, children with
  | [], [] => Complete used peak
  | wanted :: more, child :: rest =>
      if identity child =? wanted then
        if (depth child <? max_depth) && (used + count child <=? max_nodes) then
          check_children more rest (S position) (used + count child) (Nat.max peak (S (depth child)))
        else Rejected (Excess position)
      else Rejected (WrongIdentity position)
  | _, _ => Rejected WrongShape
  end.

Lemma checked_summary expected children position used peak nodes maximum :
  check_children expected children position used peak = Complete nodes maximum ->
  expected = map identity children /\ nodes = used + total children /\ maximum = Nat.max peak (height children).
Proof.
  revert expected position used peak. induction children as [|child rest induction];
    intros [|wanted more] position used peak; cbn [check_children]; try discriminate.
  - intro equal. inversion equal; subst. unfold total, height. simpl. now rewrite Nat.add_0_r, Nat.max_0_r.
  - destruct (identity child =? wanted) eqn:equal; try discriminate.
    destruct ((_ <? _) && (_ <=? _)); try discriminate. intro accepted.
    destruct (induction _ _ _ _ accepted) as [same [sum high]]. apply Nat.eqb_eq in equal.
    subst. unfold total, height. cbn [map fold_right]. now rewrite Nat.add_assoc, Nat.max_assoc.
Qed.

Definition preflight (desc : Descriptor) (shape : Shape) (children : list Tree) :=
  match project desc shape (length children) with
  | None => Rejected WrongShape
  | Some expected =>
      if length expected =? length children then check_children expected children 0 1 0
      else Rejected WrongShape
  end.

Inductive Action := Freeze | Build.

Definition construct (name : Ref) (desc : Descriptor) (shape : Shape) (children : list Tree)
    (freeze : list Tree -> list Tree) :=
  match preflight desc shape children with
  | Rejected error => ([], inl error)
  | Complete _ _ =>
      let copied := freeze children in
      match preflight desc shape copied with
      | Rejected error => ([Freeze; Build], inl error)
      | Complete nodes maximum => ([Freeze; Build], inr (Value name shape copied nodes maximum))
      end
  end.

Theorem rejected_before_copy name desc shape children freeze events error :
  freeze children = children -> construct name desc shape children freeze = (events, inl error) ->
  events = [] /\ preflight desc shape children = Rejected error.
Proof.
  intros copy. unfold construct. rewrite copy. destruct (preflight desc shape children); congruence || intuition congruence.
Qed.

Definition copies events := length (filter (fun event => match event with Freeze => true | Build => false end) events).
Definition constructions events := length (filter (fun event => match event with Build => true | Freeze => false end) events).

Theorem zero_rejected_effects name desc shape children freeze events error :
  freeze children = children -> construct name desc shape children freeze = (events, inl error) ->
  copies events = 0 /\ constructions events = 0 /\
  forall value, snd (construct name desc shape children freeze) <> inr value.
Proof.
  intros copied failed. pose proof (@rejected_before_copy name desc shape children freeze events error copied failed) as [-> _].
  rewrite failed. simpl. repeat split. discriminate.
Qed.

Theorem successful_factory name desc shape children freeze events value :
  freeze children = children -> Forall Produced children ->
  construct name desc shape children freeze = (events, inr value) ->
  events = [Freeze; Build] /\ value = Value name shape children (S (total children)) (height children) /\
  Produced value /\ identity value = name /\ Fits desc shape (map identity children).
Proof.
  intros copy valid. unfold construct. rewrite copy. destruct (preflight desc shape children) eqn:checked; try discriminate.
  intro result. inversion result; subst. unfold preflight in checked.
  destruct (project desc shape (length children)) as [expected|] eqn:matches; try discriminate.
  destruct (length expected =? length children); try discriminate.
  destruct (checked_summary _ _ _ _ _ checked) as [same [total_equal height_equal]]. subst.
  split; [reflexivity|]. split; [reflexivity|]. split. econstructor; eauto. split. reflexivity. eapply projection_sound. eassumption.
Qed.

End Factory.

Definition Registry := Ref -> option Descriptor.
Inductive Conforms (registry : Registry) : Tree -> Prop :=
| conforms : forall name shape children nodes maximum desc,
    registry name = Some desc -> Fits desc shape (map identity children) ->
    Forall (Conforms registry) children -> Conforms registry (Value name shape children nodes maximum).

Fixpoint visit_children (visit : Tree -> nat -> option nat) (types : list Ref) (children : list Tree)
    (used : nat) : option nat :=
  match types, children with
  | [], [] => Some used
  | expected :: more, child :: rest =>
      if identity child =? expected then
        match visit child used with Some charged => visit_children visit more rest charged | None => None end
      else None
  | _, _ => None
  end.

Section Validation.
Variable registry : Registry.
Variables node_limit depth_limit : nat.
Variable local_limits : Tree -> bool.

Fixpoint scan_fields (visit : Tree -> nat -> option nat) (expected : Fields)
    (actual : list (nat * Tree)) (used : nat) : option nat :=
  match expected, actual with
  | [], [] => Some used
  | (id, wanted) :: more, (key, child) :: rest =>
      if key =? id then
        if identity child =? wanted then
          match visit child used with Some charged => scan_fields visit more rest charged | None => None end
        else None
      else None
  | _, _ => None
  end.

Theorem fields_in_order visit expected actual used final :
  scan_fields visit expected actual used = Some final ->
  project_fields expected (map fst actual) = Some (map snd expected) /\
  visit_children visit (map snd expected) (map snd actual) used = Some final.
Proof.
  unfold project_fields. assert (spec : scan_fields visit expected actual used = Some final ->
    map fst actual = map fst expected /\ visit_children visit (map snd expected) (map snd actual) used = Some final).
  { revert expected used. induction actual as [|[key child] rest induction]; intros [|[id wanted] more] used;
      simpl; try discriminate; auto.
    destruct (key =? id) eqn:order; try discriminate. apply Nat.eqb_eq in order. subst.
    destruct (identity child =? wanted); try discriminate. destruct (visit child used); try discriminate.
    intro accepted. destruct (induction _ _ accepted) as [ids children]. now rewrite ids. }
  intro accepted. destruct (spec accepted) as [same visits]. rewrite same.
  destruct (list_eq_dec Nat.eq_dec _ _); intuition.
Qed.

Fixpoint validate (fuel level : nat) (tree : Tree) (used : nat) : option nat :=
  match fuel with
  | 0 => None
  | S remaining =>
      if (level <=? depth_limit) && (used <? node_limit) then
        match tree with Value name shape children _ _ =>
          match registry name with
          | None => None
          | Some descriptor =>
              match project descriptor shape (length children) with
              | None => None
              | Some expected => if local_limits tree then
                  visit_children (validate remaining (S level)) expected children (S used) else None
              end
          end
        end
      else None
  end.

Lemma visit_sound visit children types used final :
  (forall child before after, In child children -> visit child before = Some after ->
    Conforms registry child /\ after = before + logical_nodes child /\ after <= node_limit) ->
  used <= node_limit -> visit_children visit types children used = Some final ->
  types = map identity children /\ Forall (Conforms registry) children /\
  final = used + fold_right (fun child prior => logical_nodes child + prior) 0 children /\ final <= node_limit.
Proof.
  revert types used. induction children as [|child rest induction]; intros [|expected more] used valid bounded;
    simpl; try discriminate.
  - intro result. inversion result; subst. repeat split; auto; lia.
  - destruct (identity child =? expected) eqn:equal; try discriminate.
    destruct (visit child used) as [charged|] eqn:head; try discriminate.
    destruct (valid child used charged (or_introl eq_refl) head) as [correct [sum limit]].
    intro result. specialize (induction more charged). assert (remaining : forall child before after,
        In child rest -> visit child before = Some after ->
        Conforms registry child /\ after = before + logical_nodes child /\ after <= node_limit).
    { intros item prior next member. apply valid. now right. }
    destruct (induction remaining limit result) as [tail [all [cost bound]]].
    apply Nat.eqb_eq in equal. subst. split; auto. split. now constructor. lia.
Qed.

Theorem validation_sound fuel level tree used final :
  validate fuel level tree used = Some final ->
  Conforms registry tree /\ final = used + logical_nodes tree /\ final <= node_limit.
Proof.
  revert level tree used final. induction fuel as [|fuel induction]; intros level [name shape children nodes maximum] used final;
    simpl; try discriminate.
  destruct ((level <=? depth_limit) && (used <? node_limit)) eqn:limits; try discriminate.
  apply andb_true_iff in limits. destruct limits as [_ charged]. apply Nat.ltb_lt in charged.
  destruct (registry name) as [descriptor|] eqn:found; try discriminate.
  destruct (project descriptor shape (length children)) as [types|] eqn:projection; try discriminate.
  destruct (local_limits _) eqn:local; try discriminate. intro result.
  assert (step : forall child before after, In child children -> validate fuel (S level) child before = Some after ->
      Conforms registry child /\ after = before + logical_nodes child /\ after <= node_limit).
  { intros child before after _. apply induction. }
  destruct (visit_sound _ _ _ step charged result) as [same [all [cost bound]]].
  subst. split. econstructor; [eassumption | eapply projection_sound; eassumption | assumption]. lia.
Qed.

Theorem validated_snapshot expected tree final :
  identity tree = expected -> Produced tree -> validate (count tree) 0 tree 0 = Some final ->
  identity tree = expected /\ Conforms registry tree /\ final = count tree /\ final <= node_limit.
Proof.
  intros same built accepted. pose proof (cache_exact built) as [nodes _].
  destruct (validation_sound _ _ _ _ accepted) as [exact [sum bound]]. intuition lia.
Qed.
End Validation.

Theorem invisible_case cases id : ~ In id (map fst cases) -> select_case id cases = None.
Proof.
  induction cases as [|[key payload] rest induction]. reflexivity.
  simpl. intro absent. destruct (key =? id) eqn:equal.
  - apply Nat.eqb_eq in equal. tauto.
  - apply induction. tauto.
Qed.

Theorem public_field_projection fields ids children :
  project_fields fields ids = Some (map identity children) ->
  ids = map fst fields /\ map identity children = map snd fields /\
  forall key, ~ In key (map fst fields) -> ~ In key ids.
Proof.
  unfold project_fields. destruct (list_eq_dec Nat.eq_dec ids (map fst fields)); try discriminate.
  intro same. inversion same. subst. intuition.
Qed.

Inductive Segment := Field (key : nat) | Case (key : nat) | Index (position : nat).
Inductive Code := UnknownField | UnknownCase | ProjectionUnavailable | TypeMismatch | LimitExceeded.
Definition Diagnostic := (Code * list Segment)%type.
Definition case_path (selected : option nat) := match selected with None => [] | Some id => [Case id] end.

Fixpoint read_field (key : nat) (fields : list (nat * Tree)) : option Tree :=
  match fields with
  | [] => None
  | (id, child) :: rest => if id =? key then Some child else read_field key rest
  end.

Definition lookup_field selected key fields : Diagnostic + Tree :=
  match read_field key fields with
  | None => inl (UnknownField, case_path selected ++ [Field key])
  | Some child => inr child
  end.

Theorem missing_field selected key fields :
  ~ In key (map fst fields) -> lookup_field selected key fields = inl (UnknownField, case_path selected ++ [Field key]).
Proof.
  unfold lookup_field. induction fields as [|[id child] rest induction]; simpl; auto.
  intro absent. destruct (id =? key) eqn:equal.
  - apply Nat.eqb_eq in equal. tauto.
  - apply induction. tauto.
Qed.

Definition lookup_case (selected requested : nat) (tree : Tree) : Diagnostic + Tree :=
  if selected =? requested then inr tree else inl (UnknownCase, [Case requested]).

Theorem missing_case cases id payload key tree :
  select_case id cases = Some payload -> ~ In key (map fst cases) ->
  lookup_case id key tree = inl (UnknownCase, [Case key]).
Proof.
  intros present absent. unfold lookup_case. destruct (id =? key) eqn:equal; auto.
  apply Nat.eqb_eq in equal. subst. rewrite invisible_case in present; congruence.
Qed.

Definition publish (value : Tree) (validation : Diagnostic + unit) : Diagnostic + Tree :=
  match validation with inl diagnostic => inl diagnostic | inr _ => inr value end.

Theorem failure_publication value diagnostic :
  publish value (inl diagnostic) = inl diagnostic /\ forall partial, publish value (inl diagnostic) <> inr partial.
Proof. split; [reflexivity|discriminate]. Qed.

Theorem validation_fuel tree : Produced tree -> 0 < count tree /\
  forall name shape children nodes maximum, tree = Value name shape children nodes maximum ->
  forall child, In child children -> S (count child) <= count tree.
Proof.
  intros produced_tree. split.
  - destruct tree. inversion produced_tree; subst. simpl. lia.
  - intros name shape children nodes maximum -> child member. simpl. eapply child_smaller; eauto.
Qed.

Print Assumptions projection_sound.
Print Assumptions projection_complete.
Print Assumptions cache_exact.
Print Assumptions construction_exact.
Print Assumptions child_smaller.
Print Assumptions checked_summary.
Print Assumptions rejected_before_copy.
Print Assumptions zero_rejected_effects.
Print Assumptions successful_factory.
Print Assumptions fields_in_order.
Print Assumptions visit_sound.
Print Assumptions validation_sound.
Print Assumptions validated_snapshot.
Print Assumptions invisible_case.
Print Assumptions public_field_projection.
Print Assumptions missing_field.
Print Assumptions missing_case.
Print Assumptions failure_publication.
Print Assumptions validation_fuel.
