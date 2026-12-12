require "test_helper"

  #:policy
  class MyPolicy < Struct.new(:user, :model)
    def create?
      user == Module && model.id.nil?
    end

    def new?
      user == Class
    end
  end
  #:policy end

#--
# with policy
class DocsPunditProcTest < Minitest::Spec
  Song = Struct.new(:id)

  #:pundit
  class Create < Trailblazer::Operation
    step Model( Song, :new )
    step Policy::Pundit(MyPolicy, :create?)
    # ...
  end
  #:pundit end

  it { assert_equal T.railway(Create), %([:"model.build", :policy]) }
  it {
    result = Create.(params: {}, current_user: Module)
    assert_equal result[:model].inspect, %(#<struct DocsPunditProcTest::Song id=nil>)
    assert result.success?
  }
  it {
    result = Create.(params: {})
    assert_equal result[:model].inspect, %(#<struct DocsPunditProcTest::Song id=nil>)
    assert result.failure?
  }

  # it do
  # #:pundit-result
  #   result = Create.(params: {}, current_user: Module)
  #   result[:"result.policy.default"].success? #=> true
  #   result[:"result.policy.default"][:policy] #=> #<MyPolicy ...>
  # #:pundit-result end
  #   assert_equal result[:"result.policy.default"].success?, true
  #   assert_equal result[:"result.policy.default"][:policy].is_a?(MyPolicy), true

  # end

  it "{ctx[:policy.result]) keeps the Pundit instance, configuration, and outcome" do
    result = Create.(params: {}, current_user: Module)

    assert_equal result[:"policy.result"].success?, true
    assert_equal result[:"policy.result"].policy, MyPolicy.new(Module, Song.new)
    assert_equal result[:"policy.result"].context, Trailblazer::Macro::Policy::Pundit::Context.new(policy_class: MyPolicy, action: :create?)
  end

  #---
  #- replace
  class New < Create
    step Policy::Pundit( MyPolicy, :new? ), replace: :policy
  end

  it { assert_equal T.railway(New), %([:"model.build", :policy]) }
  it {
    result = New.(params: {}, current_user: Class )
    assert_equal result[:model].inspect, %(#<struct DocsPunditProcTest::Song id=nil>)
    assert result.success?
  }
  it {
    result = New.(params: {}, current_user: nil )
    assert_equal result[:model].inspect, %(#<struct DocsPunditProcTest::Song id=nil>)
    assert result.failure?
  }

  #---
  #- override with :name
  class Edit < Trailblazer::Operation
    step Policy::Pundit( MyPolicy, :create?, name: "first" ), id: "policy.first.eval"
    step Policy::Pundit( MyPolicy, :new?,    name: "second" )
  end

  class Update < Edit
    step Policy::Pundit( MyPolicy, :new?, name: "first" ), replace: "policy.first.eval"
  end

  it { assert_equal T.railway(Edit), %(["policy.first.eval", :"policy.second"]) }
  it {
    result = Edit.(params: {}, current_user: Class)
    assert_equal result[:model].inspect, %(nil)
    assert result.failure?
  }
  it { assert_equal T.railway(Update), %([:"policy.first", :"policy.second"]) }
  it {
    result = Update.(params: {}, current_user: Class)
    assert_equal result[:model].inspect, %(nil)
    assert result.success?
  }

  #---
  # dependency injection
  class AnotherPolicy < MyPolicy
    def create?
      true
    end
  end

  it "is compatible with Patch
  we can replace the decider node (if we know the path)
this could be done via WrapRuntime, too" do
    patch = Trailblazer::Circuit::Node::Patch
my_strategy_to_replace_the_entire_task_wrap =
      Trailblazer::Activity::DSL::Feature::Patch::Strategy.new(
        ->(id, node) {
          # step node_for_call_task: node, id: id, replace: id, inherit: true
          #
          # The problem is, we cannot use {step replace, inherit} because it will reset the :outputs, so we really
          # brute-force the new circuit into the Topology.
          config.circuit = Trailblazer::Circuit::Adds.(
            config.circuit,
            [
              id, node,
              :replace, id
            ]
          )
        }
      )


    # pp Trailblazer::Circuit::Node::Introspect.find_path(my_top_node, [:policy, :"task_wrap.call_task", :invoke_policy, :build_pundit])
    # TODO: nest Topologys and replace a nested Pundit policy.
    my_mock_policy = ->(*) { false }

    my_mock_pundit_build_policy_step = ->(lib_ctx, flow_options, _, **) do
      return lib_ctx, flow_options, AnotherPolicy.new
    end

    my_adds = [[:my_build_pundit, Trailblazer::Circuit::Node[my_mock_pundit_build_policy_step, Trailblazer::Circuit::Task::Adapter::LibInterface], :replace, :build_pundit]]

    my_create_node = Trailblazer::Circuit::Node::Patch.(
      Create.to_node,
      [
        patch::Option[:policy, my_strategy_to_replace_the_entire_task_wrap], # replace the entire tw pipe node.
        patch::Option[:"task_wrap.call_task", patch::Strategy], # replace pipe from Wrap in tw using Circuit:::Patch.
        patch::Option[:invoke_policy, patch::Strategy], # replace block activity in pipe using Circuit:::Patch.
      ],
      adds: my_adds,
    )

    # Trailblazer::Developer.puts(my_create_node.task)

    # Create isn't changed
    lib_ctx, _ = assert_run Create, terminus: :failure, seq: []
    assert_equal lib_ctx[:target_ctx][:"policy.result"].policy, MyPolicy.new(nil, Song.new)

    lib_ctx, _ = assert_run my_create_node.task, terminus: :success, seq: []
    assert_equal lib_ctx[:target_ctx][:"policy.result"].policy, AnotherPolicy.new(nil, nil)
  end

  it {
    skip "implement DI via NodeWrap"

    result =
  #:di-call
  Create.(params: {},
    current_user:            Module,
    :"policy.default.eval" => Trailblazer::Operation::Policy::Pundit.build(AnotherPolicy, :create?)
  )
  #:di-call end
    assert_equal result[:model].inspect, %(#<struct DocsPunditProcTest::Song id=nil>)
    assert result.success?
  }
end

#-
# with name:
class PunditWithNameTest < Minitest::Spec
  Song = Struct.new(:id)

  #:name
  class Create < Trailblazer::Operation
    step Model( Song, :new )
    step Policy::Pundit( MyPolicy, :create?, name: "after_model" )
    # ...
  end
  #:name end


  it {
  #:name-call
  result = Create.(params: {}, current_user: Module)
  result[:"policy.after_model.result"].success? #=> true
  #:name-call end
  assert_equal result[:"policy.after_model.result"].success?, true }
end

#---
# class-level guard
# class DocsGuardClassLevelTest < Minitest::Spec
#   #:class-level
#   class Create < Trailblazer::Operation
#     step Policy::Guard[ ->(options) { options["current_user"] == Module } ],
#       before: "operation.new"
#     #~pipe--only
#     step ->(options) { options["x"] = true }
#     #~pipe--only end
#   end
#   #:class-level end

#   it { Create.(); Create["result.policy"].must_be_nil }
#   it { Create.(params: {}, current_user: Module)["x"], true }
#   it { Create.(params: {}                          )["x"].must_be_nil }
# end



# TODO:
#policy.default
