/// Snapshot of the venue's master data as served by `GET /masterdata`.
class MasterData {
  const MasterData({
    required this.areas,
    required this.tables,
    required this.stations,
    required this.categories,
    required this.articles,
    required this.modifierGroups,
    this.paymentMethods = const [],
    this.settings = const VenueSettings(),
  });

  factory MasterData.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) parse) => [
      for (final item in (json[key] as List<dynamic>? ?? <dynamic>[]))
        parse(item as Map<String, dynamic>),
    ];
    return MasterData(
      areas: list('areas', Area.fromJson),
      tables: list('tables', DiningTable.fromJson),
      stations: list('stations', Station.fromJson),
      categories: list('categories', ArticleCategory.fromJson),
      articles: list('articles', Article.fromJson),
      modifierGroups: list('modifierGroups', ModifierGroup.fromJson),
      paymentMethods: list('paymentMethods', PaymentMethod.fromJson),
      settings: json['settings'] is Map<String, dynamic>
          ? VenueSettings.fromJson(json['settings'] as Map<String, dynamic>)
          : const VenueSettings(),
    );
  }

  final List<Area> areas;
  final List<DiningTable> tables;
  final List<Station> stations;
  final List<ArticleCategory> categories;
  final List<Article> articles;
  final List<ModifierGroup> modifierGroups;

  /// Active payment methods in display order.
  final List<PaymentMethod> paymentMethods;
  final VenueSettings settings;

  Article? article(int id) {
    for (final article in articles) {
      if (article.id == id) {
        return article;
      }
    }
    return null;
  }

  DiningTable? table(int id) {
    for (final table in tables) {
      if (table.id == id) {
        return table;
      }
    }
    return null;
  }

  ModifierGroup? modifierGroup(int id) {
    for (final group in modifierGroups) {
      if (group.id == id) {
        return group;
      }
    }
    return null;
  }

  /// Name of a modifier in any group, null if it is no longer on the menu.
  String? modifierName(int id) {
    for (final group in modifierGroups) {
      for (final modifier in group.modifiers) {
        if (modifier.id == id) {
          return modifier.name;
        }
      }
    }
    return null;
  }

  String? stationName(int id) {
    for (final station in stations) {
      if (station.id == id) {
        return station.name;
      }
    }
    return null;
  }

  /// Categories directly below [parentId] (null = top level), sorted for display.
  List<ArticleCategory> childrenOf(int? parentId) =>
      categories.where((c) => c.parentId == parentId).toList()..sort((a, b) {
        final bySort = a.sortOrder.compareTo(b.sortOrder);
        return bySort != 0 ? bySort : a.name.compareTo(b.name);
      });

  /// Whether the category or one of its subcategories contains articles.
  bool hasArticlesIn(int categoryId) =>
      articlesOf(categoryId).isNotEmpty ||
      childrenOf(categoryId).any((c) => hasArticlesIn(c.id));

  List<Article> articlesOf(int categoryId) =>
      articles.where((a) => a.categoryId == categoryId).toList();

  List<DiningTable> tablesOf(int areaId) =>
      tables.where((t) => t.areaId == areaId).toList();
}

/// Venue wide settings from the admin UI; missing values fall back to the defaults.
class VenueSettings {
  const VenueSettings({
    this.coursesEnabled = true,
    this.followUpEnabled = true,
    this.completionEnabled = true,
    this.categoryFoldersEnabled = false,
    this.paymentEnabled = false,
  });

  factory VenueSettings.fromJson(Map<String, dynamic> json) =>
      VenueSettings(
        coursesEnabled: json['coursesEnabled'] as bool? ?? true,
        followUpEnabled: json['followUpEnabled'] as bool? ?? true,
        completionEnabled: json['completionEnabled'] as bool? ?? true,
        categoryFoldersEnabled: json['categoryFoldersEnabled'] as bool? ?? false,
        paymentEnabled: json['paymentEnabled'] as bool? ?? false,
      );

  /// Whether articles can be assigned to courses ("Gang").
  final bool coursesEnabled;

  /// Whether items can be added to an open order. If not, every submission is a new order.
  final bool followUpEnabled;

  /// Whether waiters complete orders by hand. If not, the server completes them once all
  /// stations are done.
  final bool completionEnabled;

  /// Whether the menu shows the categories as folders instead of one long page.
  final bool categoryFoldersEnabled;

  /// Whether the waiter settles the bill before an order is sent.
  final bool paymentEnabled;
}

/// A way to pay. For [cash] the waiter enters the amount handed over and sees the change.
class PaymentMethod {
  const PaymentMethod({
    required this.id,
    required this.name,
    this.cash = false,
  });

  factory PaymentMethod.fromJson(Map<String, dynamic> json) => PaymentMethod(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String,
    cash: json['cash'] as bool? ?? false,
  );

  final int id;
  final String name;
  final bool cash;
}

class Area {
  const Area({required this.id, required this.name, this.color});

  factory Area.fromJson(Map<String, dynamic> json) => Area(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String,
    color: json['color'] as String?,
  );

  final int id;
  final String name;

  /// `#RRGGBB` or null.
  final String? color;
}

class DiningTable {
  const DiningTable({
    required this.id,
    required this.areaId,
    required this.label,
    this.color,
  });

  factory DiningTable.fromJson(Map<String, dynamic> json) => DiningTable(
    id: (json['id'] as num).toInt(),
    areaId: (json['areaId'] as num).toInt(),
    label: json['label'] as String,
    color: json['color'] as String?,
  );

  final int id;
  final int areaId;
  final String label;

  /// `#RRGGBB`, already resolved by the server (own colour, else the area's); may be null.
  final String? color;
}

class Station {
  const Station({required this.id, required this.name});

  factory Station.fromJson(Map<String, dynamic> json) =>
      Station(id: (json['id'] as num).toInt(), name: json['name'] as String);

  final int id;
  final String name;
}

class ArticleCategory {
  const ArticleCategory({
    required this.id,
    required this.name,
    required this.sortOrder,
    this.parentId,
    this.color,
  });

  factory ArticleCategory.fromJson(Map<String, dynamic> json) =>
      ArticleCategory(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        parentId: (json['parentId'] as num?)?.toInt(),
        color: json['color'] as String?,
      );

  final int id;
  final String name;
  final int sortOrder;
  final int? parentId;

  /// `#RRGGBB`, already resolved by the server (own colour, else the parent's); may be null.
  final String? color;
}

class Article {
  const Article({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.price,
    required this.modifierGroupIds,
    this.shortName,
    this.stationId,
    this.soldOut = false,
    this.color,
  });

  factory Article.fromJson(Map<String, dynamic> json) => Article(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String,
    shortName: json['shortName'] as String?,
    categoryId: (json['categoryId'] as num).toInt(),
    price: (json['price'] as num?)?.toDouble() ?? 0,
    stationId: (json['stationId'] as num?)?.toInt(),
    soldOut: json['soldOut'] as bool? ?? false,
    color: json['color'] as String?,
    modifierGroupIds: [
      for (final id in (json['modifierGroupIds'] as List<dynamic>? ?? <dynamic>[]))
        (id as num).toInt(),
    ],
  );

  final int id;
  final String name;
  final String? shortName;
  final int categoryId;

  /// Informational only: payment happens outside of BonFlow.
  final double price;
  final int? stationId;
  final List<int> modifierGroupIds;

  /// Temporarily unavailable: shown, but cannot be ordered.
  final bool soldOut;

  /// `#RRGGBB`, already resolved by the server (own colour, else category's).
  final String? color;
}

class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.name,
    required this.multiSelect,
    required this.modifiers,
  });

  factory ModifierGroup.fromJson(Map<String, dynamic> json) => ModifierGroup(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String,
    multiSelect: json['multiSelect'] as bool? ?? false,
    modifiers: [
      for (final item in (json['modifiers'] as List<dynamic>? ?? <dynamic>[]))
        Modifier.fromJson(item as Map<String, dynamic>),
    ],
  );

  final int id;
  final String name;
  final bool multiSelect;
  final List<Modifier> modifiers;
}

class Modifier {
  const Modifier({required this.id, required this.name});

  factory Modifier.fromJson(Map<String, dynamic> json) =>
      Modifier(id: (json['id'] as num).toInt(), name: json['name'] as String);

  final int id;
  final String name;
}
