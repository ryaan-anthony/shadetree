# #582 (owner, 2026-12-02: keep #505's tradeoff, tell the client): a quote or invoice sent again
# as a revision (QTE-06, PAY-02) says so on the client page and in the email, so a changed
# document never passes as the first one. An invoice whose total moved says by how much:
#
#   "Updated quote Q-0003 (revision 2). It replaces the earlier version."
#   "Updated invoice INV-0001: now $2,756.00. It was $2,544.00."
module RevisionNotice
  def revision_notice
    return if revision.to_i <= 1 || draft?

    name = is_a?(Invoice) ? "#{kind_label.downcase} #{number}" : "quote #{number}"
    was = previous_revision_total
    return "Updated #{name}: now #{total.format}. It was #{was.format}." if was && was != total

    "Updated #{name} (revision #{revision}). It replaces the earlier version."
  end

  private

  # What the client was last sent (an invoice's: its total; a quote's can differ by its
  # options, so quotes only say they replace the earlier version).
  def previous_revision_total
    return unless is_a?(Invoice)

    previous = revisions.reverse.find { _1.number < revision }
    previous&.total
  end
end
