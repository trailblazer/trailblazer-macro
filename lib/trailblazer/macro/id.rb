module Trailblazer
  module Macro
    module Id
      module_function

      def call(user_proc, macro:, id: nil, macro_index:, hint: nil, separator: "/")
        return id if id

        id = if hint == []
          nil
        elsif hint
          hint
        else
          id = hint_from_class(user_proc) || macro_index
        end

        [macro, id].compact.join(separator).to_sym
      end

      def hint_from_class(user_proc)
        return user_proc if user_proc.is_a?(Symbol)
        return user_proc.name if user_proc.is_a?(Class) && user_proc.name
        return
      end
    end
  end
end
