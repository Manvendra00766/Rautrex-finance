/// User-defined payee alias and category mapping for a UPI VPA (`merchant_alias`).
class MerchantAlias {
  final String vpa;
  final String displayName;
  final String? category;

  const MerchantAlias({
    required this.vpa,
    required this.displayName,
    this.category,
  });

  factory MerchantAlias.fromMap(Map<String, dynamic> map) {
    return MerchantAlias(
      vpa: (map['vpa'] as String? ?? '').trim().toLowerCase(),
      displayName: (map['display_name'] as String? ?? '').trim(),
      category: map['category'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'vpa': vpa.trim().toLowerCase(),
      'display_name': displayName.trim(),
      'category': category,
    };
  }
}
