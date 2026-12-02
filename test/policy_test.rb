require "test_helper"

class PolicyTest < Minitest::Spec
  it "we can write our own Policy classes as follows" do
    class MyPolicy < Struct.new(:current_user, :action)
      def allowed?
        action == :create && current_user.role == :admin
      end

      class Context < Struct.new(:action)
        # Translate TRB lib interface to your actual policy interface.
        def decide(lib_ctx, flow_options, signal, target_ctx:, **)
          current_user  = target_ctx[:current_user]
          policy_object = MyPolicy.new(current_user, action)

          decision = policy_object.allowed?

          # Note that you don't have to necessarily return a {policy_object}, can be nil, if
          # your implementation doesn't require it.
          return lib_ctx, flow_options, [decision, policy_object]
        end
      end

      def self.build_for(action, **options)
        context = Context.new(action)
        # the node could also be an entire Circuit.
        node = Trailblazer::Circuit::Node[:decide, Trailblazer::Circuit::Task::Adapter::LibInterface::InstanceMethod]

        return Trailblazer::Macro::Policy.build_for(node, policy_context: context, name: :my_policy, exec_context: context)
      end
    end

    def MyPolicy(action)

    end

    user_class = Struct.new(:role)

    pp MyPolicy.build_for(:create)

    id_for_node, my_policy_node = MyPolicy.build_for(:create)
    assert_equal id_for_node, :"policy.my_policy"

    lib_ctx, _ = assert_run node: my_policy_node, target_ctx: {current_user: admin = user_class.new(:admin)}, terminus: Trailblazer::Activity::Right
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].success?, true
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].failure?, false
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].policy, MyPolicy.new(admin, :create)
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].context.to_h, {action: :create}

    lib_ctx, _ = assert_run node: my_policy_node, target_ctx: {current_user: someone = user_class.new(:someone)}, terminus: Trailblazer::Activity::Left
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].success?, false
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].failure?, true
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].policy, MyPolicy.new(someone, :create)
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy.result"].context.to_h, {action: :create}
  end

  let(:my_policy_provider) { ->(lib_ctx, flow_options, signal, **) { return lib_ctx, flow_options, [false, "provider"] } }

  it "Policy.build allows to override the {:ctx_key_for_result}, the :id is hardcoded" do
    id_for_node, my_policy_node = Trailblazer::Macro::Policy.build_for(my_policy_provider, policy_context: {}, ctx_key_for_result: :my_policy_result)

    assert_equal id_for_node, :policy # ID can be overridden via #step.

    lib_ctx, _ = assert_run node: my_policy_node, terminus: Trailblazer::Activity::Left, exec_context: nil, seq: []

    assert_equal lib_ctx[:target_ctx][:my_policy_result].success?, false
  end

  it "Policy.build allows {:name}" do
    id_for_node, my_policy_node = Trailblazer::Macro::Policy.build_for(my_policy_provider, policy_context: {}, name: :my)

    assert_equal id_for_node, :"policy.my"

    lib_ctx, _ = assert_run node: my_policy_node, terminus: Trailblazer::Activity::Left, exec_context: nil, seq: []

    assert_equal lib_ctx[:target_ctx][:"policy.my.result"].success?, false
  end

  it "Policy.build defaults" do
    id_for_node, my_policy_node = Trailblazer::Macro::Policy.build_for(my_policy_provider, policy_context: {})

    assert_equal id_for_node, :policy

    lib_ctx, _ = assert_run node: my_policy_node, terminus: Trailblazer::Activity::Left, exec_context: nil, seq: []

    assert_equal lib_ctx[:target_ctx][:"policy.result"].success?, false
  end
end
