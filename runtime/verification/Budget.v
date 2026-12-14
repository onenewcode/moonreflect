From Coq Require Import List Arith Bool Lia.
Require Import Value.
Import ListNotations.
Set Implicit Arguments.

Local Notation Position := nat.
Definition Parents := Position -> option Position.
Definition Ordered (parents : Parents) size :=
  forall index, index < size -> match parents index with
    | None => index = 0
    | Some parent => parent < index
    end.
Definition append_parent (parents : Parents) size index : Parents :=
  fun probe => if probe =? size then Some index else parents probe.

Theorem initial_position : Ordered (fun _ => None) 1.
Proof. unfold Ordered. intros. lia. Qed.

Theorem child_index parents size index : Ordered parents size -> index < size ->
  Ordered (append_parent parents size index) (S size) /\
  append_parent parents size index size = Some index /\
  forall prior, prior < size -> append_parent parents size index prior = parents prior.
Proof.
  intros ordered bound. unfold Ordered, append_parent. split.
  - intros probe inside. destruct (probe =? size) eqn:same.
    + apply Nat.eqb_eq in same. lia.
    + apply Nat.eqb_neq in same. apply ordered. lia.
  - rewrite Nat.eqb_refl. split; auto. intros prior old.
    destruct (prior =? size) eqn:same; auto. apply Nat.eqb_eq in same. lia.
Qed.

Fixpoint ancestry (parents : Parents) fuel index :=
  match fuel with
  | 0 => []
  | S rest => index :: match parents index with None => [] | Some parent => ancestry parents rest parent end
  end.

Theorem ancestor_order parents size fuel index : Ordered parents size -> index < size -> index < fuel ->
  let chain := ancestry parents fuel index in
  In index chain /\ In 0 chain /\ NoDup chain /\ Forall (fun item => item <= index) chain.
Proof.
  revert index. induction fuel as [|fuel induction]; intros index ordered inside enough; [lia|].
  cbn. specialize (ordered index inside) as smaller. destruct (parents index) as [parent|] eqn:entry.
  - destruct (induction parent ordered ltac:(lia) ltac:(lia)) as [self [root [unique below]]].
    split; [now left|]. split; [now right|]. split.
    + constructor; [|assumption]. intro cycle. rewrite Forall_forall in below. specialize (below index cycle). lia.
    + constructor; [lia|]. rewrite Forall_forall in *. intros child member. specialize (below child member). lia.
  - subst index. repeat split; simpl; auto. constructor; [simpl; tauto|constructor].
Qed.

Theorem parent_termination parents size : Ordered parents size ->
  well_founded (fun parent index => index < size /\ parents index = Some parent).
Proof.
  intros ordered index. induction index using lt_wf_ind. constructor.
  intros parent [inside found]. apply H. specialize (ordered _ inside). now rewrite found in ordered.
Qed.

Definition Edge := (nat * nat)%type.
Definition Children := Position -> Edge -> option Position.
Definition Indexed (parents : Parents) (children : Children) size :=
  forall parent key child, children parent key = Some child ->
    parent < child /\ child < size /\ parents child = Some parent /\
    forall other token, children other token = Some child -> parent = other /\ key = token.
Definition same_edge (parent : Position) (key : Edge) other token :=
  (parent =? other) && (fst key =? fst token) && (snd key =? snd token).
Definition insert (children : Children) parent key size : Children :=
  fun other token => if same_edge parent key other token then Some size else children other token.

Lemma edge_spec parent key other token : same_edge parent key other token = true <->
    parent = other /\ key = token.
Proof.
  destruct key, token. unfold same_edge. simpl. rewrite !andb_true_iff, !Nat.eqb_eq.
  split; intuition congruence.
Qed.

Theorem empty_index : Indexed (fun _ => None) (fun _ _ => None) 1.
Proof. unfold Indexed. discriminate. Qed.

Theorem install_child parents children size parent key : Indexed parents children size ->
  parent < size -> children parent key = None ->
  Indexed (append_parent parents size parent) (insert children parent key size) (S size) /\
  insert children parent key size parent key = Some size /\
  forall other token, children other token <> None ->
    insert children parent key size other token = children other token.
Proof.
  intros valid inside fresh. unfold Indexed, insert, append_parent. split.
  - intros old edge child. destruct (same_edge parent key old edge) eqn:here.
    + apply edge_spec in here. destruct here as [<- <-]. intro equal. inversion equal; subst.
      rewrite Nat.eqb_refl. split; [lia|]. split; [lia|]. split; [reflexivity|]. intros candidate token;
        destruct (same_edge parent key candidate token) eqn:found; intro result;
        [apply edge_spec in found; tauto|destruct (valid _ _ _ result) as [_ [bound _]]; lia].
    + intro found. destruct (valid _ _ _ found) as [below [bound [ancestor unique]]].
      rewrite (proj2 (Nat.eqb_neq child size)) by lia. split; [lia|]. split; [lia|]. split; [assumption|].
      intros candidate token; destruct (same_edge parent key candidate token) eqn:selected;
        intro result; [inversion result; lia | apply unique; assumption].
  - rewrite (proj2 (edge_spec parent key parent key)) by auto. split; [reflexivity|].
    intros other token existing. destruct (same_edge parent key other token) eqn:match_key; auto.
    apply edge_spec in match_key. destruct match_key as [<- <-]. contradiction.
Qed.

Definition Coverage := Position -> nat.
Definition bump (covered : Coverage) index amount : Coverage :=
  fun probe => if probe =? index then covered probe + amount else covered probe.
Fixpoint add_coverage (covered : Coverage) (chain : list Position) amount : Coverage :=
  match chain with
  | [] => covered
  | index :: more => add_coverage (bump covered index amount) more amount
  end.

Theorem coverage_exact chain covered amount probe : NoDup chain ->
  add_coverage covered chain amount probe = covered probe + if in_dec Nat.eq_dec probe chain then amount else 0.
Proof.
  revert covered. induction chain as [|index more induction]; intros covered unique; [simpl; lia|].
  inversion unique as [|head tail absent old]; subst. cbn [add_coverage]. rewrite induction by assumption.
  unfold bump. destruct (probe =? index) eqn:match_index;
    destruct (in_dec Nat.eq_dec probe more); destruct (in_dec Nat.eq_dec probe (index :: more));
    first [apply Nat.eqb_eq in match_index | apply Nat.eqb_neq in match_index]; simpl in *; intuition subst; try lia; tauto.
Qed.

Record State := Counters { used : nat; covered : Coverage; reserved : Position -> bool }.
Definition zero := Counters 0 (fun _ => 0) (fun _ => false).
Definition Bounded limit state := used state <= limit /\ covered state 0 = used state /\
  forall probe, covered state probe <= used state.
Definition Chain (path : list Position) := NoDup path /\ In 0 path.
Definition charge limit state path amount :=
  if amount <=? limit - used state then
    Some (Counters (used state + amount) (add_coverage (covered state) path amount) (reserved state))
  else None.

Theorem initial_bounds limit : Bounded limit zero.
Proof. unfold Bounded, zero. simpl. intuition lia. Qed.

Theorem charge_success limit state path amount next :
  Bounded limit state -> Chain path -> charge limit state path amount = Some next ->
  Bounded limit next /\ used next = used state + amount /\ reserved next = reserved state /\
  forall probe, covered next probe = covered state probe + if in_dec Nat.eq_dec probe path then amount else 0.
Proof.
  intros [bounded [root all]] [unique includes]. unfold charge. destruct (amount <=? _) eqn:fits; try discriminate.
  apply Nat.leb_le in fits. intro result. inversion result; subst. unfold Bounded. simpl.
  rewrite coverage_exact by assumption. destruct (in_dec Nat.eq_dec 0 path); [|contradiction].
  repeat split; try lia; intro probe; rewrite coverage_exact by assumption; auto.
  specialize (all probe). destruct (in_dec Nat.eq_dec probe path); lia.
Qed.

Definition commit (state : State) (pending : option State) :=
  match pending with None => (false, state) | Some next => (true, next) end.

Theorem charge_rejection limit state path amount : Bounded limit state ->
  (commit state (charge limit state path amount) = (false, state) <-> limit < used state + amount) /\
  (forall next, commit state (charge limit state path amount) = (false, next) -> next = state).
Proof.
  intros [bounded _]. unfold charge. destruct (amount <=? _) eqn:fits;
    first [apply Nat.leb_le in fits|apply Nat.leb_gt in fits]; simpl; split;
    [split; intros; try discriminate; lia|congruence|split; intros; auto; lia|congruence].
Qed.

Definition account limit state (path : list Position) index count :=
  let missing := count - covered state index in
  if 0 <? missing then charge limit state path missing else Some state.

Theorem account_success limit state path index count next :
  Bounded limit state -> Chain path -> In index path -> account limit state path index count = Some next ->
  Bounded limit next /\ covered next index = Nat.max (covered state index) count /\
  used next = used state + (count - covered state index) /\
  (forall other, ~ In other path -> covered next other = covered state other).
Proof.
  intros valid chain member. unfold account. destruct (0 <? _) eqn:missing.
  - intro accepted. destruct (@charge_success limit state path _ next valid chain accepted) as [safe [total [_ exact]]].
    split; [assumption|]. split.
    + rewrite exact. destruct (in_dec Nat.eq_dec index path); [lia|contradiction].
    + split; [assumption|]. intros other absent. rewrite exact. destruct (in_dec Nat.eq_dec other path); [contradiction|lia].
  - apply Nat.ltb_ge in missing. intro equal. inversion equal; subst. intuition lia.
Qed.

Theorem account_repeat limit state path index count next :
  Bounded limit state -> Chain path -> In index path -> account limit state path index count = Some next ->
  account limit next path index count = Some next.
Proof.
  intros valid chain member accepted.
  destruct (@account_success limit state path index count next valid chain member accepted) as [_ [maximum _]].
  unfold account. rewrite maximum. destruct (0 <? _) eqn:missing; auto. apply Nat.ltb_lt in missing. lia.
Qed.

Theorem shared_occurrences limit state left right first second count middle final :
  Bounded limit state -> Chain left -> Chain right -> In first left -> In second right -> ~ In second left ->
  covered state first = 0 -> covered state second = 0 ->
  account limit state left first count = Some middle -> account limit middle right second count = Some final ->
  used final = used state + count + count /\ covered final 0 = used final.
Proof.
  intros valid first_path second_path here there separate fresh other left_ok right_ok.
  destruct (@account_success limit state left first count middle valid first_path here left_ok) as [safe [_ [paid unchanged]]].
  destruct (@account_success limit middle right second count final safe second_path there right_ok) as [[_ [root _]] [_ [total _]]].
  specialize (unchanged second separate). intuition lia.
Qed.

Definition mark state index := Counters (used state) (covered state)
  (fun probe => if probe =? index then true else reserved state probe).
Definition reserve_one limit state path index (is_value : bool) :=
  if reserved state index then (true, state) else
  match charge limit state path (if is_value then 1 else 0) with
  | None => (false, state)
  | Some next => (true, mark next index)
  end.

Theorem reserve_step limit state path index is_value ok next :
  Bounded limit state -> Chain path -> reserve_one limit state path index is_value = (ok, next) ->
  Bounded limit next /\ used state <= used next /\
  (ok = false -> next = state) /\ (ok = true -> reserved next index = true /\
  used next = used state + if reserved state index then 0 else if is_value then 1 else 0).
Proof.
  intros valid chain. unfold reserve_one. destruct (reserved state index) eqn:prior.
  - intro result. inversion result; subst. intuition lia.
  - destruct (charge limit state path _) as [charged|] eqn:paid; intro result; inversion result; subst.
    + destruct (@charge_success limit state path _ charged valid chain paid) as [safe [amount _]].
      unfold Bounded, mark in *. simpl. rewrite Nat.eqb_refl. intuition lia.
    + split; [assumption|]. split; [lia|]. split; [auto|discriminate].
Qed.

Fixpoint reserve limit (is_value : Position -> bool) state chain :=
  match chain with
  | [] => (true, state)
  | index :: rest =>
      if reserved state index then (true, state) else
      match reserve limit is_value state rest with
      | (false, prior) => (false, prior)
      | (true, prior) => reserve_one limit prior chain index (is_value index)
      end
  end.

Definition Rooted chain := NoDup chain /\ (chain = [] \/ last chain 0 = 0).

Theorem rooted_ancestry parents size fuel index : Ordered parents size -> index < size -> index < fuel ->
  Rooted (ancestry parents fuel index).
Proof.
  intros ordered inside enough. split.
  - exact (proj1 (proj2 (proj2 (@ancestor_order parents size fuel index ordered inside enough)))).
  - right. revert index inside enough. induction fuel as [|fuel induction]; intros index inside enough; [lia|].
    cbn [ancestry]. specialize (ordered index inside) as smaller. destruct (parents index) as [parent|].
    + specialize (induction parent ltac:(lia) ltac:(lia)). destruct fuel; [lia|]. exact induction.
    + exact smaller.
Qed.

Lemma last_member (index : Position) rest : In (last (index :: rest) 0) (index :: rest).
Proof.
  revert index. induction rest as [|second tail induction]; intro index; [now left|]. right. apply induction.
Qed.

Lemma rooted_chain index rest : Rooted (index :: rest) -> Chain (index :: rest) /\ Rooted rest.
Proof.
  intros [unique [impossible|root]]; [discriminate|]. inversion unique; subst. split.
  - split; [assumption|]. rewrite <- root at 1. apply last_member.
  - split; [assumption|]. destruct rest as [|second tail]; [now left|]. right. exact root.
Qed.

Theorem reserve_bounded limit is_value state chain ok next :
  Bounded limit state -> Rooted chain -> reserve limit is_value state chain = (ok, next) ->
  Bounded limit next /\ used state <= used next /\
  (ok = true -> forall index rest, chain = index :: rest -> reserved next index = true).
Proof.
  revert ok next. induction chain as [|index rest induction]; intros ok next valid root; cbn [reserve].
  - intro result. inversion result; subst. split; [assumption|]. split; [lia|]. intros _ head tail. discriminate.
  - destruct (rooted_chain root) as [current tail]. destruct (reserved state index) eqn:known.
    + intro result. inversion result; subst. split; [assumption|]. split; auto.
      intros _ head more equal. inversion equal; subst. assumption.
    + destruct (reserve limit is_value state rest) as [success prior] eqn:parents.
      destruct (induction success prior valid tail eq_refl) as [safe [monotone _]].
      destruct success.
      * intro result. destruct (@reserve_step limit prior _ index _ ok next safe current result) as [bounded [increase [_ marked]]].
        split; [assumption|]. split; [lia|]. intros accepted head more equal. inversion equal; subst. now apply marked.
      * intro result. inversion result; subst. split; [assumption|]. split; [assumption|]. discriminate.
Qed.

Theorem reserve_idempotent limit is_value state index rest next :
  Bounded limit state -> Rooted (index :: rest) -> reserve limit is_value state (index :: rest) = (true, next) ->
  reserve limit is_value next (index :: rest) = (true, next).
Proof.
  intros valid path success.
  destruct (@reserve_bounded limit is_value state _ true next valid path success) as [_ [_ marked]].
  cbn [reserve]. now rewrite (marked eq_refl index rest eq_refl).
Qed.

Theorem case_free limit state path index next : Bounded limit state -> Chain path ->
  reserve_one limit state path index false = (true, next) -> used next = used state.
Proof.
  intros valid chain success.
  destruct (@reserve_step limit state path index false true next valid chain success) as [_ [_ [_ marked]]].
  destruct (marked eq_refl) as [_ exact]. destruct (reserved state index); simpl in *; lia.
Qed.

Theorem reserve_frame limit is_value state path ok next probe :
  Bounded limit state -> Rooted path -> reserve limit is_value state path = (ok, next) ->
  ~ In probe path -> reserved next probe = reserved state probe /\ covered next probe = covered state probe.
Proof.
  revert ok next. induction path as [|index rest induction]; intros ok next valid rooted; cbn [reserve].
  - intro result. inversion result. auto.
  - destruct (reserved state index) eqn:known; [intro result; inversion result; auto|].
    destruct (rooted_chain rooted) as [chain suffix].
    destruct (reserve limit is_value state rest) as [success prior] eqn:parents.
    intros result absent. assert (outside : ~ In probe rest) by (intro member; apply absent; now right).
    destruct (induction success prior valid suffix eq_refl outside) as [unchanged framed].
    destruct success; [|inversion result; subst; auto]. unfold reserve_one in result.
    destruct (reserved prior index); [inversion result; subst; auto|].
    destruct (charge limit prior (index :: rest) (if is_value index then 1 else 0)) as [charged|] eqn:paid;
      [|inversion result; subst; auto].
    destruct (@reserve_bounded limit is_value state _ true prior valid suffix parents) as [safe _].
    destruct (@charge_success limit prior _ _ charged safe chain paid) as [_ [_ [same exact]]].
    inversion result; subst. simpl. rewrite same, exact. destruct (in_dec Nat.eq_dec probe (index :: rest)); [contradiction|].
    rewrite (proj2 (Nat.eqb_neq probe index)) by (intro equal; apply absent; now left). intuition lia.
Qed.

Fixpoint pending (is_value : Position -> bool) state chain :=
  match chain with
  | [] => 0
  | index :: rest => if reserved state index then 0 else
      pending is_value state rest + if is_value index then 1 else 0
  end.

Theorem reserve_exact limit is_value state path ok next :
  Bounded limit state -> Rooted path -> reserve limit is_value state path = (ok, next) ->
  used next = Nat.min limit (used state + pending is_value state path) /\
  (ok = true <-> used state + pending is_value state path <= limit).
Proof.
  revert ok next. induction path as [|index rest induction]; intros ok next valid rooted; cbn [reserve pending].
  - intro result. inversion result; subst. destruct valid as [bound _]. intuition lia.
  - destruct (reserved state index) eqn:known.
    + intro result. inversion result; subst. destruct valid as [bound _]. intuition lia.
    + destruct (rooted_chain rooted) as [chain suffix].
      destruct (reserve limit is_value state rest) as [success prior] eqn:parents.
      destruct (induction success prior valid suffix eq_refl) as [prefix enough].
      destruct success.
      * pose proof (proj1 enough eq_refl) as fits.
        destruct (@reserve_bounded limit is_value state _ true prior valid suffix parents) as [safe _].
        assert (absent : ~ In index rest) by (destruct rooted as [unique _]; inversion unique; assumption).
        destruct (@reserve_frame limit is_value state _ true prior index valid suffix parents absent) as [untouched _].
        unfold reserve_one. rewrite untouched, known.
        destruct (charge limit prior (index :: rest) (if is_value index then 1 else 0)) as [charged|] eqn:paid;
          intro result; inversion result; subst.
        -- destruct (@charge_success limit prior _ _ charged safe chain paid) as [[bounded _] [amount _]].
           simpl. intuition lia.
        -- pose proof (@charge_rejection limit next (index :: rest) (if is_value index then 1 else 0) safe) as [failure _].
           rewrite paid in failure. specialize (proj1 failure eq_refl) as excess. destruct (is_value index); intuition lia.
      * intro result. inversion result; subst. assert (excess : used state + pending is_value state rest > limit).
        { destruct (le_gt_dec (used state + pending is_value state rest) limit); auto. exfalso. discriminate (proj2 enough l). }
        intuition lia.
Qed.

Definition account_value limit is_value state index rest tree :=
  match reserve limit is_value state (index :: rest) with
  | (false, prior) => (false, prior)
  | (true, prior) => commit prior (account limit prior (index :: rest) index (count tree))
  end.

Theorem reserved_payment limit is_value state index rest tree next :
  Bounded limit state -> Rooted (index :: rest) -> Produced tree -> reserved state index = true ->
  account_value limit is_value state index rest tree = (true, next) ->
  Bounded limit next /\ used next = used state + (logical_nodes tree - covered state index) /\
  covered next index = Nat.max (covered state index) (logical_nodes tree) /\
  (forall other, ~ In other (index :: rest) ->
    reserved next other = reserved state other /\ covered next other = covered state other).
Proof.
  intros valid rooted built known. unfold account_value. cbn [reserve]. rewrite known.
  destruct (rooted_chain rooted) as [chain _]. destruct (cache_exact built) as [size _].
  match goal with |- commit _ ?payment = _ -> _ => destruct payment as [paid|] eqn:result end; [|discriminate].
  intro success. inversion success; subst next.
  destruct (@account_success limit state _ index _ paid valid chain (or_introl eq_refl) result)
    as [safe [exact [total frame]]]. rewrite <- size. split; [assumption|]. split; [assumption|]. split; [assumption|].
  intros other absent. split; [|now apply frame]. unfold account in result.
  destruct (0 <? _) eqn:missing; [|now inversion result].
  destruct (@charge_success limit state _ _ paid valid chain result) as [_ [_ [same _]]]. now rewrite same.
Qed.

Theorem prepaid_occurrences limit is_value state first left second right tree middle final :
  Bounded limit state -> Rooted (first :: left) -> Rooted (second :: right) -> Produced tree ->
  reserved state first = true -> reserved state second = true -> ~ In second (first :: left) ->
  covered state first = 1 -> covered state second = 1 ->
  account_value limit is_value state first left tree = (true, middle) ->
  account_value limit is_value middle second right tree = (true, final) ->
  used final + 2 = used state + logical_nodes tree + logical_nodes tree /\ covered final 0 = used final.
Proof.
  intros valid first_path second_path built here there separate one another first_ok second_ok.
  destruct (@reserved_payment limit is_value state first left tree middle valid first_path built here first_ok)
    as [safe [first_cost [_ frame]]]. destruct (frame second separate) as [same unchanged].
  rewrite there in same. destruct (@reserved_payment limit is_value middle second right tree final
    safe second_path built same second_ok) as [[_ [root _]] [second_cost _]].
  pose proof (validation_fuel built) as [positive _]. pose proof (cache_exact built) as [exact _]. intuition lia.
Qed.

Theorem account_failure limit is_value state index rest tree next :
  Bounded limit state -> Rooted (index :: rest) ->
  account_value limit is_value state index rest tree = (false, next) ->
  Bounded limit next /\ used state <= used next /\
  (reserve limit is_value state (index :: rest) = (false, next) \/
   (reserve limit is_value state (index :: rest) = (true, next) /\
    used next + (count tree - covered next index) > limit)).
Proof.
  intros valid rooted. unfold account_value.
  destruct (reserve limit is_value state (index :: rest)) as [success prior] eqn:parents.
  destruct (@reserve_bounded limit is_value state _ success prior valid rooted parents) as [safe [increase _]].
  destruct success; [|intro result; inversion result; subst; auto]. unfold account.
  destruct (0 <? count tree - covered prior index) eqn:positive; [|discriminate].
  destruct (@charge_rejection limit prior (index :: rest) (count tree - covered prior index) safe) as [reject same].
  intro failed. specialize (same next failed). subst next. intuition lia.
Qed.

Definition descend limit depth := if depth <? limit then Some (S depth) else None.
Theorem descent_measure limit depth child : descend limit depth = Some child ->
  child = S depth /\ child <= limit /\ limit - child < limit - depth.
Proof.
  unfold descend. destruct (depth <? limit) eqn:fitted; try discriminate.
  apply Nat.ltb_lt in fitted. intro result. inversion result. lia.
Qed.
Theorem controlled_termination limit : well_founded (fun child depth => descend limit depth = Some child).
Proof.
  intro depth. remember (limit - depth) as remaining eqn:measure. revert depth measure.
  induction remaining using lt_wf_ind. intros depth measure. constructor. intros child success.
  apply (H (limit - child)); [|reflexivity]. pose proof (descent_measure _ _ success). lia.
Qed.

Definition smaller (child parent : Tree) := Produced parent /\
  exists name shape children nodes maximum, parent = Value name shape children nodes maximum /\ In child children.
Theorem completed_termination : well_founded smaller.
Proof.
  intro tree. remember (count tree) as weight eqn:measure. revert tree measure.
  induction weight using lt_wf_ind. intros tree measure. constructor.
  intros child [built [name [shape [children [nodes [maximum [same member]]]]]]].
  subst tree. apply (H (count child)); [|reflexivity]. rewrite measure. simpl. eapply child_smaller; eauto.
Qed.

Lemma visit_extensional first second children types used :
  (forall child before, In child children -> first child before = second child before) ->
  visit_children first types children used = visit_children second types children used.
Proof.
  revert types used. induction children as [|child rest induction]; intros [|expected more] used agree; simpl; auto.
  rewrite (agree child used (or_introl eq_refl)). destruct (identity child =? expected); auto.
  destruct (second child used); auto. apply induction. intros. apply agree. now right.
Qed.

Theorem validation_total registry nodes depth local tree : Produced tree ->
  forall first second level used, count tree <= first -> count tree <= second ->
  validate registry nodes depth local first level tree used = validate registry nodes depth local second level tree used.
Proof.
  induction tree as [tree induction] using (well_founded_induction completed_termination).
  intros built first second level used earlier later. pose proof (validation_fuel built) as [positive _].
  destruct first as [|first], second as [|second]; try lia. destruct tree as [name shape children amount peak].
  cbn [validate]. destruct ((_ <=? _) && (_ <? _)); auto. destruct (registry name) as [descriptor|]; auto.
  destruct (project descriptor shape (length children)) as [expected|]; auto. destruct (local _); auto.
  apply visit_extensional. intros child before member.
  assert (less : smaller child (Value name shape children amount peak)).
  { split; [assumption|]. exists name, shape, children, amount, peak. auto. }
  pose proof (@child_smaller name shape children amount peak child built member) as bound. simpl in earlier, later.
  apply (induction child less); try lia. inversion built; subst. rewrite Forall_forall in *. auto.
Qed.

Lemma total_append first second : total (first ++ second) = total first + total second.
Proof. induction first; simpl; [reflexivity|]. rewrite IHfirst. lia. Qed.

Lemma height_contains child children : In child children -> S (depth child) <= height children.
Proof.
  induction children as [|head rest induction]; [contradiction|].
  change (In child (head :: rest) -> S (depth child) <= Nat.max (S (depth head)) (height rest)).
  intros [<-|later]; [apply Nat.le_max_l|]. specialize (induction later). lia.
Qed.

Theorem validation_window registry nodes maximum local fuel level used name shape prefix child suffix amount peak types before :
  Produced (Value name shape (prefix ++ child :: suffix) amount peak) ->
  level + peak <= maximum -> used + amount <= nodes ->
  visit_children (validate registry nodes maximum local fuel (S level)) types prefix (S used) = Some before ->
  Produced child /\ S level + depth child <= maximum /\ before + count child + total suffix <= nodes /\
  before < nodes /\ count child < amount /\ maximum - S level < maximum - level.
Proof.
  intros built tall within earlier.
  pose proof (@visit_sound registry nodes (validate registry nodes maximum local fuel (S level))
    prefix types (S used) before) as visits.
  assert (charged : S used <= nodes) by (inversion built; subst; lia).
  specialize (visits (fun node prior after _ accepted =>
    @validation_sound registry nodes maximum local fuel (S level) node prior after accepted) charged earlier).
  destruct visits as [_ [_ [sum _]]].
  assert (member : In child (prefix ++ child :: suffix)) by (apply in_or_app; right; now left).
  pose proof (@height_contains child _ member) as height_bound.
  inversion built as [actual kind children count maximum_depth desc project produced size high]; subst.
  rewrite Forall_app in produced. destruct produced as [previous tail]. inversion tail as [|head rest good later]; subst.
  assert (exact : total prefix = fold_right (fun item cost => logical_nodes item + cost) 0 prefix).
  { clear -previous. induction previous; simpl; [reflexivity|]. rewrite (proj1 (cache_exact H)), IHprevious. reflexivity. }
  pose proof (proj1 (validation_fuel good)) as positive. rewrite total_append in *. simpl in *. intuition lia.
Qed.

Print Assumptions initial_position.
Print Assumptions child_index.
Print Assumptions ancestor_order.
Print Assumptions parent_termination.
Print Assumptions empty_index.
Print Assumptions install_child.
Print Assumptions coverage_exact.
Print Assumptions initial_bounds.
Print Assumptions charge_success.
Print Assumptions charge_rejection.
Print Assumptions account_success.
Print Assumptions account_repeat.
Print Assumptions shared_occurrences.
Print Assumptions reserve_step.
Print Assumptions rooted_ancestry.
Print Assumptions reserve_bounded.
Print Assumptions reserve_idempotent.
Print Assumptions case_free.
Print Assumptions reserve_frame.
Print Assumptions reserve_exact.
Print Assumptions reserved_payment.
Print Assumptions prepaid_occurrences.
Print Assumptions account_failure.
Print Assumptions descent_measure.
Print Assumptions controlled_termination.
Print Assumptions completed_termination.
Print Assumptions validation_total.
Print Assumptions validation_window.
