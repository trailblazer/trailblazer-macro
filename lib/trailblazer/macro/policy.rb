module Trailblazer
  module Macro
    module Policy
      module_function

      def build_for(decider_node, policy_context:, **options)
        id_for_node, ctx_key_for_result = ids_for(**options)

        rows = [
          [:invoke_policy, node: decider_node], # this is the actual implementation, Pundit, Guard, etc.
          [:build_result, Runtime.method(:build_result), Circuit::Task::Adapter::LibInterface,
            connections: {true => [nil, Activity::Right], false => [nil, Activity::Left]},
          ]
        ]

        # DISCUSS: injections?
        #   injections = {                          # :"policy.default.eval"
        #     Trailblazer::Activity::Railway.Inject(path) => ->(*) { condition }
        #   }
        options_for_builder = options.slice(:exec_context) # DISCUSS: this could be implemented directly via Circuit::Builder.

        node = Circuit.Builder(
          *rows,
          merge_to_lib_ctx: {
            ctx_key_for_result: ctx_key_for_result,
            policy_context:     policy_context
          },
          **options_for_builder,
        )

        return id_for_node, node
      end

      def build(*args, **options)
        id_for_node, node = build_for(*args, **options)

        {
          id: id_for_node,
          node_for_call_task: node
        }
      end

      def ids_for(name: nil, separator: ".", **options)
        segments = [:policy, name].compact

        id_for_node = Macro.id_for(nil, macro: :policy, macro_index: nil, hint: name, separator: separator)

        ctx_key_for_result = ctx_key_for_result_for(**options) || [*segments, :result].join(separator).to_sym

        return id_for_node, ctx_key_for_result
      end

      def ctx_key_for_result_for(ctx_key_for_result: false, **)
        return ctx_key_for_result
      end

      module Runtime # DISCUSS: there are other ways to share this behavior with Pundit and Guard.
        module_function

        def build_result(lib_ctx, flow_options, (decision, policy), target_ctx:, policy_context:, ctx_key_for_result:, **)
          target_ctx[ctx_key_for_result] = Result.new(policy, policy_context, decision)

          return lib_ctx.merge(target_ctx: target_ctx), flow_options, decision
        end
      end

      class Result < Struct.new(:policy, :context, :decision)
        def success? = decision
        def failure? = !success?
      end
    end # Policy
  end
end
