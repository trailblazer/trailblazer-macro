require "test_helper"


# TODO: explicit test that no Each internal lib_ctx variables leak to outside (test lib_ctx eq)

# step Macro::Each(:report_templates, key: :report_template) {
#   step Subprocess(ReportTemplate::Update), input: :input_report_template
#   left :set_report_template_errors
# }

# def report_templates(ctx, **)      ctx["result.contract.default"].report_templates
# end

class EachTest < Minitest::Spec
  class Composer < Struct.new(:full_name, :email)
  end

  class Mailer
    def self.send(**options)
      @send_options << options
    end

    class << self
      attr_accessor :send_options
    end
  end

#@ operation has {#composers_for_each}
  module B
    class Song < Struct.new(:id, :title, :band, :composers)
      def self.find_by(id:)
        if id == 2
          return Song.new(id, nil, nil, [Composer.new("Fat Mike", "mike@fat.wreck"), Composer.new("El Hefe")])
        end

        if id == 3
          return Song.new(id, nil, nil, [Composer.new("Fat Mike", "mike@fat.wreck"), Composer.new("El Hefe", "scammer@spam")])
        end

        Song.new(id, nil, nil, [Composer.new("Fat Mike"), Composer.new("El Hefe")])
      end
    end

    #:each
    module Song::Activity
      class Cover < Trailblazer::Operation
        step :model
        #:each-dataset
        step Each(dataset_from: :composers_for_each, collect: true) {
          step :notify_composers
        }
        #:each-dataset end
        step :rearrange

        # "decider interface"
        def composers_for_each(ctx, model:, **)
          model.composers
        end
        #:iterated-value
        def notify_composers(ctx, index:, item:, **)
          ctx[:value] = [index, item.full_name]
        end
        #:iterated-value end

        #~meths
        def model(ctx, params:, **)
          ctx[:model] = Song.find_by(id: params[:id])
        end

        include T.def_steps(:rearrange)
        #~meths end
      end
    end
    #:each end
  end # B

  it "allows a dataset compute in the hosting activity" do
  #@ {:dataset} is not part of the {ctx}.
    lib_ctx, _ = assert_run B::Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      seq: [:rearrange],
      terminus: :success

    assert_equal lib_ctx, {
      target_ctx: {
        params: {id: 1},
        seq: [:rearrange],
        model: B::Song.find_by(id: 1),
        collected_from_each: [[0, "Fat Mike"], [1, "El Hefe"],]
      }
    }

=begin
    #:collected_from_each
    #~ctx_to_result
    ctx = {params: {id: 1}} # Song 1 has two composers.

    signal, (ctx, _) = Trailblazer::Activity.(Song::Activity::Cover, ctx)

    puts ctx[:collected_from_each] #=> [[0, "Fat Mike"], [1, "El Hefe"]]
    #~ctx_to_result end
    #:collected_from_each end
=end
  end

  module CoverMethods
    def notify_composers(ctx, index:, item:, **)
      ctx[:value] = [index, item.full_name]
    end

    def model(ctx, params:, **)
      ctx[:model] = EachTest::B::Song.find_by(id: params[:id])
    end

    include T.def_steps(:rearrange)
  end

  module ComposersForEach
    def composers_for_each(ctx, model:, **)
      model.composers
    end
  end

#@ operation has dedicated step {#find_composers}
  module C
    class Song < B::Song; end

    module Song::Activity
      class Cover < Trailblazer::Operation
        step :model
        step :find_composers

        step Each(collect: true) {
          step :notify_composers
        }, In() => {:composers => :dataset}, id: "Each" # FIXME: id doesn't work
        step :rearrange

        def find_composers(ctx, model:, **)
          # You could also say {ctx[:dataset] = model.composers},
          # and wouldn't need the In() mapping.
          ctx[:composers] = model.composers
        end
        #~meths
        include CoverMethods
        #~meths end
      end
    end
  end # C

  it "dataset can come from the hosting activity" do
#@ {:dataset} is not part of the outgoing {ctx}.
  lib_ctx, _ = assert_run B::Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
    seq: [:rearrange], terminus: :success

  assert_equal lib_ctx[:target_ctx], {
      params: {id: 1},
      seq: [:rearrange],
      model: B::Song.find_by(id: 1),
      collected_from_each: [[0, "Fat Mike"], [1, "El Hefe"],]
    }
  end

  it "dataset coming via In() from the operation" do
  #@ {:dataset} is not part of the {ctx}.
    lib_ctx, _ = assert_run C::Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      seq: [:rearrange], terminus: :success

    assert_equal lib_ctx, target_ctx: {
      params: {id: 1},
      model: C::Song.find_by(id: 1),
      composers: [Composer.new("Fat Mike"), Composer.new("El Hefe")],
      collected_from_each: [[0, "Fat Mike"], [1, "El Hefe"],],
      seq: [:rearrange]
    }
  end

#@ {:item_key}
  module E
    class Song < B::Song; end

    Mailer = Class.new(EachTest::Mailer)

    #:composer
    module Song::Activity
      class Cover < Trailblazer::Operation
        #~meths
        step :model
        #:item_key
        step Each(dataset_from: :composers_for_each, item_key: :composer) {
          step :notify_composers
        }
        #:item_key end
        step :rearrange


        # circuit-step interface! "decider interface"
        def composers_for_each(ctx, model:, **)
          model.composers
        end
        include CoverMethods
        #~meths end
        def notify_composers(ctx, index:, composer:, **)
          Mailer.send(to: composer.email, message: "#{index}) You, #{composer.full_name}, have been warned about your song being copied.")
        end
      end
    end
    #:composer end
  end # E

  it "{item_key: :composer}" do
    E::Mailer.send_options = []

    lib_ctx, _ = assert_run E::Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      seq: [:rearrange], terminus: :success

    assert_equal lib_ctx, {
      target_ctx: {
        model: B::Song.find_by(id: 1),
        params: {id: 1}, seq: [:rearrange],
      }
    }

    assert_equal E::Mailer.send_options, [{:to=>nil, :message=>"0) You, Fat Mike, have been warned about your song being copied."}, {:to=>nil, :message=>"1) You, El Hefe, have been warned about your song being copied."}]
  end

#@ failure in Each
  module F
    class Song < B::Song; end

    class Notify
      def self.send_email(email)
        return if email.nil?
        true
      end
    end

    module Song::Activity
      class Cover < Trailblazer::Operation
        step :model
        step Each(dataset_from: :composers_for_each, collect: true) {
          step :notify_composers
        }
        step :rearrange

        def notify_composers(ctx, item:, **)
          if Notify.send_email(item.email)
            ctx[:value] = item.email # let's collect all emails that could be sent.
            return true
          else
            # ctx[:value] = "test" # TODO: test this, too!
            return false
          end
        end
        #~meths

        # circuit-step interface! "decider interface"
        def composers_for_each(ctx, model:, **)
          model.composers
        end
        include CoverMethods
        #~meths end
      end
    end
  end # F

  it "failure in Each" do
    # last iteration fails:
    lib_ctx, _ = assert_run F::Song::Activity::Cover, target_ctx: {params: {id: 2}, seq: []},
      seq: [],
      terminus: :failure

    assert_equal lib_ctx, {target_ctx: {
      params: {id: 2},
      seq: [],
      model: B::Song.find_by(id: 2),
      collected_from_each: ["mike@fat.wreck", nil],
    }}

    # first iteration fails:
    lib_ctx, _ = assert_run F::Song::Activity::Cover, target_ctx: {params: {id: 999}, seq: []},
      seq: [],
      terminus: :failure

    assert_equal lib_ctx, {target_ctx: {
      params: {id: 999}, seq: [],
      model: B::Song.find_by(id: 999),
      collected_from_each: [nil],
    }}

    # Trailblazer::Developer.wtf?(F::Song::Activity::Cover, {params: {id: 2}, seq: []})
  end


#@ Each with operation
  module D
    class Song < B::Song; end
    Mailer = Class.new(EachTest::Mailer)

    #:operation-class
    module Song::Activity
      class Notify < Trailblazer::Operation
        step :send_email

        def send_email(ctx, index:, item:, **)
          Mailer.send(to: item.email, message: "#{index}) You, #{item.full_name}, have been warned about your song being copied.")
        end
      end
    end
    #:operation-class end

    #:operation
    module Song::Activity
      class Cover < Trailblazer::Operation
        step :model
        step Each(Notify, dataset_from: :composers_for_each)
        step :rearrange
        #~meths
        def composers_for_each(ctx, model:, **)
          model.composers
        end
        include CoverMethods
        #~meths end
      end
    end
    #:operation end
  end

  it "Each(Operation)" do
    D::Mailer.send_options = []

    lib_ctx, _ = assert_run D::Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      seq:                    [:rearrange],
      terminus: :success

    assert_equal lib_ctx, {
      target_ctx: {
        params: {id: 1}, seq: [:rearrange],
        model: D::Song.find_by(id: 1),
        # collected_from_each:  [[0, "Fat Mike"], [1, "El Hefe"],]
      }
    }
    assert_equal D::Mailer.send_options, [{:to=>nil, :message=>"0) You, Fat Mike, have been warned about your song being copied."}, {:to=>nil, :message=>"1) You, El Hefe, have been warned about your song being copied."}]
  end

#@ Each with operation with three outcomes. Notify terminates on {End.spam_email},
#  which is then routed to End.spam_alert in the hosting activity.
# NOTE: this is not documented, yet.
  module G
    class Song < B::Song; end

    module Song::Activity
      class Notify < Trailblazer::Operation
        terminus :spam_email
        # SpamEmail = Class.new(Trailblazer::Activity::Signal)

        step :send_email, Output(:failure) => Track(:spam_email)

        def send_email(ctx, index:, item:, **)
          return false if item.email == "scammer@spam"
          ctx[:value] = [index, item.full_name]
        end
      end
    end

    module Song::Activity
      class Cover < Trailblazer::Operation
        terminus :spam_alert

        step :model
        step Each(Notify, dataset_from: :composers_for_each, collect: true),
          Output(:spam_email) => Track(:spam_alert)
        step :rearrange
        #~meths
        def composers_for_each(ctx, model:, **)
          model.composers
        end
        include CoverMethods
        #~meths end
      end
    end
  end

  it "Each(Operation) with End.spam_email" do
    # Trailblazer::Developer.wtf?(G::Song::Activity::Cover, {params: {id: 3}})

    lib_ctx, _ = assert_run G::Song::Activity::Cover, target_ctx: {params: {id: 3}},
      terminus:                :spam_alert,
      seq:                    nil

    assert_equal lib_ctx, {
      target_ctx: {
        params: {id: 3},
        model:                G::Song.find_by(id: 3),
        collected_from_each:  [[0, "Fat Mike"], nil,]
      }
    }
  end
end

#@ Iteration doesn't add anything to ctx when {collect: false}.
class EachCtxDiscardedTest < Minitest::Spec
  Composer  = EachTest::Composer
  Song      = Class.new(EachTest::B::Song)

#@ iterated steps write to ctx, gets discarded.
  module Song::Activity
    class Cover < Trailblazer::Operation
      step :model
      #:write_to_ctx
      step Each(dataset_from: :composers_for_each) {
        step :notify_composers
        step :write_to_ctx
      }
      #:write_to_ctx end
      step :rearrange

      #:write
      def write_to_ctx(ctx, index:, seq:, **)
        #~meths
        seq << :write_to_ctx

        #~meths end
        ctx[:variable] = index # this is discarded!
      end
      #:write end

      #~meths
      include EachTest::CoverMethods
      include EachTest::ComposersForEach
      #~meths end
    end
  end

  it "discards {ctx[:variable]}" do
    lib_ctx, _ = assert_run Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      terminus: :success, seq: [:write_to_ctx, :write_to_ctx, :rearrange]

    assert_equal lib_ctx, {
      target_ctx: {
        model: Song.find_by(id: 1),
        # collected_from_each: [[0, "Fat Mike"], [1, "El Hefe"],]
        seq: [:write_to_ctx, :write_to_ctx, :rearrange],
        params: {id: 1}
      },
    }
  end
end

# We add {:collected_from_each} ourselves.
class EachCtxAddsCollectedFromEachTest < Minitest::Spec
  Composer  = EachTest::Composer
  Song      = Class.new(EachTest::B::Song)

  module Song::Activity
    class Cover < Trailblazer::Operation
      step :model
      step Each(dataset_from: :composers_for_each,

        # all filters called before/after each iteration!
        Inject(:collected_from_each) => ->(ctx, **) { [] }, # this is called only once.
        Out() => ->(ctx, collected_from_each:, **) {
          {collected_from_each: collected_from_each += [ctx[:value]] }
        }



      ) {
        step :notify_composers
        step :write_to_ctx
      }
      step :rearrange

      def write_to_ctx(ctx, index:, seq:, item:, **)
        seq << :write_to_ctx

        ctx[:value] = [index, item.full_name]
      end

      #~meths
      include EachTest::CoverMethods
      include EachTest::ComposersForEach
      #~meths end
    end
  end

  it "provides {:collected_from_each}" do
    lib_ctx, _ = assert_run Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      terminus: :success,
      seq: [:write_to_ctx, :write_to_ctx, :rearrange]

    assert_equal lib_ctx, {
      target_ctx: {
        params: {id: 1},
        seq: [:write_to_ctx, :write_to_ctx, :rearrange],
        model: Song.find_by(id: 1),
        collected_from_each: [[0, "Fat Mike"], [1, "El Hefe"],],
      },
    }
  end
end

#@ You can use Inject() to compute new variables.
#@ and Out() to compute what goes into the iterated {ctx}.
class EachCtxInOutTest < Minitest::Spec
  Composer  = EachTest::Composer
  Song      = Class.new(EachTest::B::Song)

  module Song::Activity
    class Cover < Trailblazer::Operation
      # mimicking Inject(:composer_index)

      step :model
      step Each(dataset_from: :composers_for_each,
        Trailblazer::Activity::VariableMapping::DSL::In(
          tuple_class: Trailblazer::Activity::VariableMapping::DSL::Inject,
          args_for_step_build: [
            ->(lib_ctx, flow_options, _, index:, **) { return lib_ctx, flow_options, index },
            adapters: Trailblazer::Activity::Step::ADAPTERS_FOR_LIB
          ],
          write_name: :composer_index,
          wrap: true
        ) => :bla,
        # all filters called before/after each iteration!
        Out() => ->(ctx, index:, variable:, **) { {:"composer-#{index}-value" => variable} }
      ) {
        step :notify_composers
        step :write_to_ctx
      }
      step :rearrange

      def write_to_ctx(ctx, composer_index:, model:, **)
        ctx[:variable] = "#{composer_index} + #{model.class.name.split('::').last}"
      end

      #~meths
      include EachTest::CoverMethods
      include EachTest::ComposersForEach
      #~meths end
    end
  end

  it "discards {ctx[:variable]}" do
    lib_ctx, _ = assert_run Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      seq: [:rearrange], terminus: :success

    assert_equal lib_ctx, target_ctx: {
      params: {id: 1},
      model: Song.find_by(id: 1),
      :"composer-0-value" => "0 + Song",
      :"composer-1-value" => "1 + Song",
      seq: [:rearrange]
    }
  end
end

class EachOuterCtxTest < Minitest::Spec

end


#@ {:errors} is first initialized with a default injection,
#@ then passed across iterations.
# TODO: similar test above with {:collected_from_each}.
class EachSharedIterationVariableTest < Minitest::Spec
  Song      = Class.new(EachTest::B::Song)

  #:inject
  module Song::Activity
    class Cover < Trailblazer::Operation
      step :model
      step Each(dataset_from: :composers_for_each,
        Inject(:messages) => ->(*) { {} },

        # all filters called before/after each iteration!
        Out() => [:messages]
      ) {
        step :write_to_ctx
      }
      step :rearrange

      def write_to_ctx(ctx, item:, messages:, index:, **)
        ctx[:messages] = messages.merge(index => item.full_name)
      end
      #~meths
      include EachTest::CoverMethods
      include EachTest::ComposersForEach
      #~meths end
    end
  end
  #:inject end

  it "passes {ctx[:messages]} across iterations and makes it grow" do
    lib_ctx, _ = assert_run Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      seq: [:rearrange], terminus: :success

    assert_equal lib_ctx, {
      target_ctx: {
        params: {id: 1},
        model: Song.find_by(id: 1),
        messages: {0=>"Fat Mike", 1=>"El Hefe"},
        seq: [:rearrange]
      }
    }
  end

end

# fixme: TEST THAT WE RETURN THE ORIGINAL INNER signal

#@ Each without any option
class EachPureTest < Minitest::Spec
  Song      = Class.new(EachTest::B::Song)

  Mailer = Class.new(EachTest::Mailer)

  #:each-pure
  module Song::Activity
    class Cover < Trailblazer::Operation
      step :model
      #:each-pure-macro
      step Each(dataset_from: :composers_for_each) {
        step :notify_composers
      }
      #:each-pure-macro end
      step :rearrange

      # "decider interface"
      #:dataset_from
      def composers_for_each(ctx, model:, **)
        model.composers
      end
      #:dataset_from end

      #:iterated
      def notify_composers(ctx, index:, item:, **)
        Mailer.send(to: item.email, message: "#{index}) You, #{item.full_name}, have been warned about your song being copied.")
      end
      #:iterated end
      #~meths
      def model(ctx, params:, **)
        ctx[:model] = Song.find_by(id: params[:id])
      end

      include T.def_steps(:rearrange)
      #~meths end
    end
  end
  #:each-pure end

  it "allows a dataset compute in the hosting activity" do
    Mailer.send_options = []
  #@ {:dataset} is not part of the {ctx}.
    assert_run Song::Activity::Cover, target_ctx: {params: {id: 1},
          model: Song.find_by(id: 1), seq: []},
      seq: [:rearrange],
      terminus: :success

    assert_equal Mailer.send_options, [{:to=>nil, :message=>"0) You, Fat Mike, have been warned about your song being copied."}, {:to=>nil, :message=>"1) You, El Hefe, have been warned about your song being copied."}]
  end
end

#~ignore
class EachConformanceTest < Minitest::Spec
  Song = EachPureTest::Song

  # this is a pure unit test.
  let(:my_cover) do
    Class.new(Song::Activity::Cover) do
      step Each(dataset_from: :composers_for_each, collect: true, Out() => [:seq]) {
        step :notify_composers
      }, replace: :"Each/composers_for_each", Out() => [:seq]
    end
  end

  it "is compatible with Circuit:::Patch" do
    patch = Trailblazer::Circuit::Node::Patch

    EachPureTest::Mailer.send_options = []

    #:patch
    # cover_patched = Trailblazer::Activity::DSL::Linear::Patch.(
    #   Song::Activity::Cover,
    #   ["Each/composers_for_each", "iterated_block"],
    #   -> { step :log_email }
    # )
    #:patch end

    my_patched_node = Trailblazer::Circuit::Node::Patch.(
      my_cover.to_node,

      [
        patch::Option[[:"Each/composers_for_each"], MY_STRATEGY_TO_PATCH_THE_TOPOLOGY_CIRCUIT], # replace the entire tw pipe node.
        patch::Option[:"task_wrap.call_task", patch::Strategy], # replace pipe from Wrap in tw using Circuit:::Patch.
        patch::Option[:user_logic, patch::Strategy], # replace block activity in pipe using Circuit:::Patch.
      ],
      adds: nil,
      strategy_for_leaf: Trailblazer::Activity::DSL::Feature::Patch::Strategy.new(->(*) { step T.def_steps(:log_email).method(:log_email) })
    )

    cover_patched = my_patched_node.task
    Trailblazer::Developer.puts(cover_patched)
    # pp Trailblazer::Developer.find_path(my_patched_node, [:"Each/composers_for_each", :"task_wrap.call_task", :user_logic])

    # DISCUSS: this is not gonna work, because the user_logic block_activity is not recomputed via subclassing, and hence
    #          the exec_context is not reset, it's still pointing to the original {Cover}.
    # cover_patched.include(T.def_steps(:log_email, :notify_composers))

  #@ Original class isn't changed.
    assert_run Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      expected_ctx_variables: {
          model: Song.find_by(id: 1),
        },
      seq: [:rearrange],
      terminus: :success

  #@ Patched class runs
  # Trailblazer::Developer.wtf?(cover_patched, [params: {id: 1}, seq: []])
    assert_run cover_patched, target_ctx: {params: {id: 1}, seq: []},
      expected_ctx_variables: {
          model: Song.find_by(id: 1),
        },
      seq: [:log_email, :log_email, :rearrange],
      terminus: :success
  end

  it "is compatible with DSL:::Patch and hides internals" do
    EachPureTest::Mailer.send_options = []

    my_patched_node = Trailblazer::Activity::DSL::Feature::Patch.(
      my_cover,
      [:"Each/composers_for_each"]
    ) { step T.def_steps(:log_email).method(:log_email) }

    # DISCUSS: this is not gonna work, because the user_logic block_activity is not recomputed via subclassing, and hence
    #          the exec_context is not reset, it's still pointing to the original {Cover}.
    # cover_patched.include(T.def_steps(:log_email, :notify_composers))

    # Original class isn't changed.
    assert_run Song::Activity::Cover, target_ctx: {params: {id: 1}, seq: []},
      expected_ctx_variables: {
          model: Song.find_by(id: 1),
        },
      seq: [:rearrange],
      terminus: :success

    assert_run my_patched_node, target_ctx: {params: {id: 1}, seq: []},
      expected_ctx_variables: {
          model: Song.find_by(id: 1),
        },
      seq: [:log_email, :log_email, :rearrange],
      terminus: :success
  end

  it "complies with {Introspect.find_path}" do
    # find_path
    node = Trailblazer::Circuit::Node::Introspect.find_path(
      Song::Activity::Cover.to_node,
      [:"Each/composers_for_each", :"task_wrap.call_task", :user_logic, :notify_composers]
    )

    assert_equal node, Song::Activity::Cover
      .config.circuit.nodes.fetch(:"Each/composers_for_each")
      .task.nodes.fetch(:"task_wrap.call_task")
      .task.nodes.fetch(:"user_logic")
      .task.config.circuit.nodes.fetch(:notify_composers)
  end

  it "tracing" do
    EachPureTest::Mailer.send_options = []
    # #:wtf
    # Trailblazer::Developer.wtf?(Song::Activity::Cover, {
    #   params: {id: 1},
    #   #~meths
    #   seq: []
    #   #~meths end
    # },
    # id: :Create,
    # )
    # #:wtf end

    out, _ = capture_io do
        result = Song::Activity::Cover.wtf?(seq: [], params: {id: 1})

        assert result.success?
      end

      assert_equal out, %(\e[30mEachPureTest::Song::Activity::Cover\e[0m
|-- \e[32mmodel\e[0m
|-- \e[30mEach/composers_for_each\e[0m
|   |-- \e[32mnotify_composers\e[0m
|   |-- \e[30mEnd.success\e[0m
|   |-- \e[32mnotify_composers\e[0m
|   `-- \e[30mEnd.success\e[0m
|-- \e[32mrearrange\e[0m
`-- \e[30mEnd.success\e[0m
)
  end
end


#@ dataset: []
class EachEmptyDatasetTest < Minitest::Spec
  it do
    my_activity = Class.new(Trailblazer::Operation) do
      step Each() {
        step :raise
      }
    end
# Trailblazer::Developer.puts(my_activity)
    assert_run my_activity, target_ctx: {dataset: []}, terminus: :success
  end

  it "we can rewire the {:empty} output to handle the case the dataset's empty" do
    my_activity = Class.new(Trailblazer::Operation) do
      step Each() {
        # step :raise
      }, Output(:empty) => Track(:failure)
    end

    assert_run my_activity, target_ctx: {dataset: []}, terminus: :failure
  end
end

class EachIDTest < Minitest::Spec
  class Validate < Trailblazer::Operation
  end

  it "assigns IDs via {Macro.id_for}" do
    my_activity = Class.new(Trailblazer::Operation) do
      step Each() {} # Each/4
      step Each(Validate) # Each/EachIDTest::Validate
      step Each() {}, id: :my_each_id
      step Each(dataset_from: :composers_for_each) {}
      step Each() {}
    end

    # pp my_activity.config.circuit.nodes.keys

    assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Each/4"]),
      my_activity.config.circuit.nodes.fetch(:"Each/4")
    assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Each/EachIDTest::Validate"]),
      my_activity.config.circuit.nodes.fetch(:"Each/EachIDTest::Validate")
    assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:my_each_id]),
      my_activity.config.circuit.nodes.fetch(:my_each_id)
    assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Each/composers_for_each"]),
      my_activity.config.circuit.nodes.fetch(:"Each/composers_for_each")
    assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Each/8"]),
      my_activity.config.circuit.nodes.fetch(:"Each/8")
  end
end

class DocsEachUnitTest < Minitest::Spec
  module ComputeItem
    def compute_item(ctx, item:, index:, **)
      ctx[:value] = "#{item}-#{index.inspect}"
    end
  end

  def self.block
    -> (*){
      step :compute_item
    }
  end

  it "with Trace" do
    activity = Class.new(Trailblazer::Operation) do
      include T.def_steps(:a, :b)
      include ComputeItem

      step :a
      step Each(&DocsEachUnitTest.block), id: "Each/1"
      step :b
    end

    # ctx = {seq: [], dataset: [3,2,1]}

    output, _ = capture_io do
      ctx, flow_options, signal = activity.wtf?(seq: [], dataset: [3,2,1])
    end

    # TODO: how do we "present" the index?
    assert_equal output.gsub(/(\.\d)+/, "").gsub(/0x\w+/, ""), %(\e[30m#<Class:>\e[0m
|-- \e[32ma\e[0m
|-- \e[30mEach/1\e[0m
|   |-- \e[32mcompute_item\e[0m
|   |-- \e[30mEnd.success\e[0m
|   |-- \e[32mcompute_item\e[0m
|   |-- \e[30mEnd.success\e[0m
|   |-- \e[32mcompute_item\e[0m
|   `-- \e[30mEnd.success\e[0m
|-- \e[32mb\e[0m
`-- \e[30mEnd.success\e[0m
)
  end

  it "Each::Circuit" do
    skip "currently, we use In/Out around the Each node to implement some logic."
    my_exec_context = Class.new do
      include ComputeItem
    end.new

    my_activity = Trailblazer::Macro::Each.build_node(collect: true, exec_context: my_exec_context, macro_index: 0, block: DocsEachUnitTest.block)[:node_for_call_task]
Trailblazer::Developer.puts(my_activity.task)

    ctx = {
      dataset: [1,2,3]
    }

    lib_ctx, _ = assert_run node: my_activity, target_ctx: ctx

    assert_equal lib_ctx[:target_ctx][:collected_from_each], ["1-0", "2-1", "3-2"]


    ctx, _, signal = activity.__(activity, ctx, circuit_options: {exec_context: my_exec_context})
    # signal, (_ctx, _) = Trailblazer::Developer.wtf?(activity, ctx, exec_context: my_exec_context)

  end


  it "accepts iterated {block}" do
    activity = Class.new(Trailblazer::Operation) do
      include ComputeItem

      step Each(collect: true) { # expects {:dataset} # NOTE: use {} not {do ... end}
        step :compute_item
      }
    end

    # Trailblazer::Developer.wtf?(activity, {dataset: ["one", "two", "three"]})

    lib_ctx, _ = assert_run activity, target_ctx: {dataset: ["one", "two", "three"]}, seq: nil, terminus: :success

    assert_equal lib_ctx, {target_ctx: {collected_from_each: ["one-0", "two-1", "three-2"], dataset: ["one", "two", "three"]}}
  end

  it "can see the entire ctx" do
    activity = Class.new(Trailblazer::Operation) do
      def compute_item_with_current_user(ctx, item:, index:, current_user:, **)
        ctx[:value] = "#{item}-#{index.inspect}-#{current_user}"
      end

      step Each(collect: true) { # expects {:dataset}
        step :compute_item_with_current_user
      }
    end

    # Trailblazer::Developer.wtf?(
    #   activity,
    #   {
    #       dataset:      ["one", "two", "three"],
    #       current_user: Object,
    #     },
    # )

    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: ["one", "two", "three"], current_user: Object}, seq: nil, terminus: :success

    assert_equal lib_ctx, {target_ctx: {**ctx, collected_from_each: ["one-0-Object", "two-1-Object", "three-2-Object"]}}
  end

  it "allows taskWrap in Each" do
    activity = Class.new(Trailblazer::Operation) do
      step Each(collect: true) { # expects {:dataset} # NOTE: use {} not {do ... end}
        step :compute_item, In() => {:current_user => :user}, In() => [:item, :index]
      }

      def compute_item(ctx, item:, index:, user:, **)
        ctx[:value] = "#{item}-#{index.inspect}-#{user}"
      end
    end

    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: ["one", "two", "three"], current_user: "Yogi"}, seq: nil, terminus: :success

    assert_equal lib_ctx, {target_ctx: {**ctx, collected_from_each: ["one-0-Yogi", "two-1-Yogi", "three-2-Yogi"]}}
  end

  it "accepts operation" do
    nested_activity = Class.new(Trailblazer::Operation) do
      step :compute_item

      def compute_item(ctx, item:, index:, **)
        ctx[:value] = "#{item}-#{index.inspect}"
      end
    end

    activity = Class.new(Trailblazer::Operation) do
      step Each(nested_activity, collect: true)  # expects {:dataset}
    end
    # Trailblazer::Developer.wtf?(activity, [{dataset: ["one", "two", "three"]}, {}])

    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: ["one", "two", "three"]}, seq: nil, terminus: :success

    assert_equal lib_ctx, {target_ctx: {**ctx, collected_from_each: ["one-0", "two-1", "three-2"]}}
  end

  it "doesn't override an existing ctx[:index]" do
   activity = Class.new(Trailblazer::Operation) do
      include T.def_steps(:a, :b)
      include ComputeItem

      step Each(collect: true, &DocsEachUnitTest.block), id: "Each/1"
      step :b
      def b(ctx, seq:, index:, **)
        ctx[:seq] = seq + [index]
      end

    end

    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: [1,2,3], index: 9, seq: []}, seq: [9], terminus: :success

    assert_equal lib_ctx, {
      target_ctx: {
        **ctx,
        collected_from_each: ["1-0", "2-1", "3-2"],
        seq: [9]
      }
      }
  end

  it "stops iterating when failure" do
    activity = Class.new(Trailblazer::Operation) do
      step Each(collect: true) {
        step :check
      }
      step :a

      include T.def_steps(:a)
      def check(ctx, item:, **)
        ctx[:value] = item.to_s #@ always collect the value, even in failure case.

        return false if item >= 3
        true
      end
    end

    #@ all works
    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: [1,2], seq: []},
      seq: [:a], terminus: :success

    assert_equal lib_ctx, {target_ctx: {**ctx, seq: [:a], collected_from_each: ["1", "2"]},}

    #@ fail at 3 but still collect 3rd iteration!
    # Trailblazer::Developer.wtf?(activity, {{dataset: [1,2,3]}, seq: []})

    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: [1,2,3], seq: []},
      seq: [],
      terminus: :failure

    assert_equal lib_ctx, {target_ctx: {**ctx, collected_from_each: ["1", "2", "3"]},}

    #@ fail at 3, skip 4
    lib_ctx, _ = assert_run activity, target_ctx: ctx={dataset: [1,2,3,4], seq: []},
      seq: [],
      terminus: :failure

    assert_equal lib_ctx, {target_ctx: {**ctx, collected_from_each: ["1", "2", "3"]},}
  end
end

class EachInEachTest < Minitest::Spec
  it "what" do
    activity = Class.new(Trailblazer::Operation) do
      step Each(item_key: :outer) {
        step :capture_outer

        step Each(dataset_from: :inner_dataset, item_key: :inner) {
          step :capture_inner
        }
      }

      def capture_outer(ctx, outer:, **)
        ctx[:seq] << outer
      end

      def capture_inner(ctx, inner:, **)
        ctx[:seq] << inner
      end

      def inner_dataset(ctx, outer:, **)
        outer.collect { |i| i * 10 }
      end
    end

    lib_ctx, _ = assert_run activity, target_ctx: {dataset: [[1,2],[3,4],[5,6]], seq: []},
      seq: [[1, 2], 10, 20, [3, 4], 30, 40, [5, 6], 50, 60], terminus: :success
  end
end

class EachWithArrayBugTest < Minitest::Spec
  it "what" do
    activity = Class.new(Trailblazer::Operation) do
      step Each(item_key: :outer, Out() => [:seq]) {
        step :capture_outer
      }

      def capture_outer(ctx, outer:, seq:, **)
        ctx[:seq] = seq + [outer]
      end
    end

    lib_ctx, _ = assert_run activity, target_ctx: {dataset: [[1,2],[3,4],[5,6]], seq: []},
      seq: [[1, 2], [3, 4], [5, 6]], terminus: :success
  end
end


