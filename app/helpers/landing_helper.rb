module LandingHelper
  # Ends a heading with Nova in place of its full stop. She stays on the last word's line.
  def nova_full_stop(text)
    *words, last = text.split
    ending = tag.span(safe_join([ last, render("shared/nova_star") ]), class: "dot-end")
    safe_join([ *words, ending ], " ")
  end
end
