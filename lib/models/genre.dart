/// Genere cinematografico. Gli id rispecchiano quelli di TMDB per coerenza
/// tra dati reali e mock (i mock usano gli stessi id).
class Genre {
  final int id;
  final String name;

  const Genre({required this.id, required this.name});

  @override
  bool operator ==(Object other) => other is Genre && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => name;
}
