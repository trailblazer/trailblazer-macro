require "test_helper"

#--
# with proc
class DocsGuardProcTest < Minitest::Spec
  #:proc
  class Create < Trailblazer::Operation
    step Policy::Guard(->(ctx, pass:, **) { pass })#, id: :policy
    #:pipeonly
    step :process

    def process(ctx, **)
      ctx[:x] = true
    end
    #:pipeonly end
  end
  #:proc end

# pp Create.config.circuit.nodes[:"policy.guard.default"]

  it { assert_nil Create.(pass: false)[:x] }

  it { assert_equal Create.(pass: true)[:x], true }

  #- result object, guard
  # it { assert_equal Create.(pass: true)[:"policy.guard.default"].success?, true }
  it { assert_equal Create.(pass: false)[:"policy.result"].success?, false }

  describe "result object in ctx" do
    let(:result) { Create.(pass: true) }

    it { assert_equal result[:"policy.result"].success?, true }
    it { assert_equal result[:"policy.result"].policy.source_location, [__FILE__, 8] }
    it { assert_equal result[:"policy.result"].context, Trailblazer::Macro::Policy::Guard::Context.new(result[:"policy.result"].policy) }
  end

  #---
  #- Guard inheritance
  class New < Create
    step Policy::Guard(->(options, current_user:, **) { current_user } ), replace: :policy
  end

  it { assert_equal Trailblazer::Core.railway(New), %([:policy, :process]) }
end

#---
# with Callable
class DocsGuardTest < Minitest::Spec
  #:callable
  class MyGuard
    def call(options, pass:, **)
      pass
    end
  end
  #:callable end

  #:callable-op
  class Create < Trailblazer::Operation
    step Policy::Guard(MyGuard.new)
    #:pipe-only
    step :process

    #~methods
    def process(options, **)
      options[:x] = true
    end
    #~methods end
    #:pipe-only end
  end
  #:callable-op end

  it { assert_nil Create.(pass: false)[:x] }

  it { assert_equal Create.(pass: true)[:x], true }
end

#---
# with method
class DocsGuardMethodTest < Minitest::Spec
  #:method
  class Create < Trailblazer::Operation
    # include Trailblazer::Macro::Policy::Constants::Policy # FIXME: automatic, please.
    Trailblazer::Developer.puts(self.config.builder.normalizers[:step])

    step Policy::Guard(:pass?)

    def pass?(options, pass:, **)
      pass
    end
    #~pipe-onlyy
    step :process
    #~methods
    def process(options, **)
      options[:x] = true
    end
    #~methods end
    #~pipe-onlyy end
  end
  #:method end

  it {
    result = Create.(pass: false)
    assert_equal result[:x], nil
    assert result.failure?
  }
  it {
    result = Create.(pass: true)
    assert_equal result[:x], true
    assert result.success?
  }
end

#---
# with name:
class DocsGuardNamedTest < Minitest::Spec
  #:name
  class Create < Trailblazer::Operation
    step Policy::Guard(->(options, current_user:, **) { current_user }, name: :"user")
    # ...
  end
  #:name end

  it { assert_equal Create.(:current_user => nil   )[:"policy.user.result"].success?, false }
  it { assert_equal Create.(:current_user => Module)[:"policy.user.result"].success?, true }

  it {
  #:name-result
  result = Create.(:current_user => true)
  result[:"policy.user.result"].success? #=> true
  #:name-result end
  }
end

#---
# dependency injection
class DocsGuardInjectionTest < Minitest::Spec
  #:di-op
  class Create < Trailblazer::Operation
    step Policy::Guard(->(options, current_user:, **) { current_user == Module } )
  end
  #:di-op end

  it {
    result = Create.(:current_user => Module)
    assert_equal result[""], nil
    assert result.success?
  }
  it {
    skip "we will implement DI using TW"
    result =
  #:di-call
  Create.(
    :current_user           => Module,
    :"policy.default.eval"  => Trailblazer::Operation::Policy::Guard.build(->(options, **) { false })
  )
  #:di-call end
    assert_equal result[""], nil
    assert result.failure?
  }
end

#---
# missing current_user throws exception
class DocsGuardMissingKeywordTest < Minitest::Spec
  class Create < Trailblazer::Operation
    step Policy::Guard(->(options, current_user:, **) { current_user == Module } )
  end

  it { assert_raises(ArgumentError) { Create.() } }
  it { assert_equal Create.(:current_user => Module).success?, true }
end

#---
# before:
class DocsGuardPositionTest < Minitest::Spec
  #:before
  class Create < Trailblazer::Operation
    step :model!
    step Policy::Guard(:authorize!),
      before: :model!
  end
  #:before end

  it { assert_equal Trailblazer::Core.railway(Create), %([:policy, :model!]) }
  it do
    #:before-pipe
      Trailblazer::Core.railway(Create)#, %([:"policy.guard.default", :process]) #=>
       # 0 ========================>operation.new
       # 1 ==================>policy.default.eval
       # 2 ===============================>model!
    #:before-pipe end
  end
end

class GuardIntrospectTest < Minitest::Spec
  it "what" do
    my_activity = Class.new(Trailblazer::Operation) do
      step Trailblazer::Operation::Policy::Guard(:my_guard)
    end

    assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:policy]),
      my_activity.config.circuit.nodes[:policy]
  end
end
