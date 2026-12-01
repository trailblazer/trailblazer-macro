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

      def self.build(action)
        context = Context.new(action)
        # the node could also be an entire Circuit.
        node = Trailblazer::Circuit::Node[:decide, Trailblazer::Circuit::Task::Adapter::LibInterface::InstanceMethod]

        return Trailblazer::Macro::Policy.build_node(node, policy_context: context, name_for_result_in_ctx: :"policy.my_policy")
      end
    end

    def MyPolicy(action)

    end

    user_class = Struct.new(:role)

    pp MyPolicy.build(:create)

    lib_ctx, _ = assert_run node: MyPolicy.build(:create), target_ctx: {current_user: admin = user_class.new(:admin)}, terminus: Trailblazer::Activity::Right
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].success?, true
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].failure?, false
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].policy, MyPolicy.new(admin, :create)
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].context.to_h, {action: :create}

    assert_run node: MyPolicy.build(:create), target_ctx: {current_user: user_class.new(:someone)}, terminus: Trailblazer::Activity::Left
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].success?, true
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].failure?, false
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].policy, MyPolicy.new(admin, :create)
    assert_equal lib_ctx[:target_ctx][:"policy.my_policy"].context.to_h, {action: :create}
  end
end
