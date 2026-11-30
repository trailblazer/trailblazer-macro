module Trailblazer
  module Macro
    module Policy
      def self.build_node(decider_node, policy_context:, name_for_result_in_ctx:)
        rows = [
          [:invoke_policy, node: decider_node], # this is the actual implementation, Pundit, Guard, etc.
          [:build_result, Runtime.method(:build_result), Circuit::Task::Adapter::LibInterface,
            connections: {true => [nil, Activity::Right], false => [nil, Activity::Left]},
            merge_to_lib_ctx: {name_for_result_in_ctx: name_for_result_in_ctx}
          ]
        ]

        # DISCUSS: injections?
        #   injections = {                          # :"policy.default.eval"
        #     Trailblazer::Activity::Railway.Inject(path) => ->(*) { condition }
        #   }
        node = Circuit.Builder(
          *rows,
          exec_context: policy_context
        )
      end

      module Runtime # DISCUSS: there are other ways to share this behavior with Pundit and Guard.
        module_function

        def build_result(lib_ctx, flow_options, (decision, policy), target_ctx:, exec_context:, name_for_result_in_ctx:, **)
          target_ctx[name_for_result_in_ctx] = Result.new(policy, exec_context, decision)

          return lib_ctx.merge(target_ctx: target_ctx), flow_options, decision
        end
      end

      class Result < Struct.new(:policy, :context, :decision)
        def success? = decision
        def failure? = !! success?
      end
    end # Policy
  end
end
