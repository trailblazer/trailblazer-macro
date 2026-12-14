require "test_helper"

class IdTest < Minitest::Spec
  it "{:id} wins" do
    assert_equal Trailblazer::Macro::Id.(:my_method, id: :my_id, macro: nil, macro_index: nil), :my_id
  end

  it "hint: []" do
    assert_equal Trailblazer::Macro::Id.(:my_method, macro: :policy, hint: [], macro_index: nil), :policy
  end

  it "separator: '.'" do
    assert_equal Trailblazer::Macro::Id.(:my_method, macro: :policy, hint: :default, macro_index: nil, separator: "."), :"policy.default"
  end
end
