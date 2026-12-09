import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hotmaps_flutter/hotmaps_flutter.dart';

Future<void> main() async {
  await HotMaps.start('YOUR_SITE_ID', options: const HotMapsOptions(appName: 'co.il.doogree.hotmaps_example'));
  runApp(const HotMapsRecorder(child: SampleApp()));
}

class SampleApp extends StatelessWidget {
  const SampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'HotMaps Flutter Sample',
        navigatorObservers: [HotMaps.navigatorObserver],
        initialRoute: '/home',
        routes: {
          '/home': (_) => const HomeScreen(),
          '/cart': (_) => const CartScreen(),
        },
      );
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Flutter Sample — Home')),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          const TextField(decoration: InputDecoration(hintText: 'Search products')),
          const TextField(obscureText: true, decoration: InputDecoration(hintText: 'Password (masked in recording)')),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => HotMaps.track('add_to_cart', {'sku': 'demo-1', 'value': 49.9}),
            child: const Text('Add to cart'),
          ),
          ElevatedButton(onPressed: () => Navigator.pushNamed(context, '/cart'), child: const Text('Open cart')),
          ElevatedButton(
            onPressed: () => HotMaps.identify('flutter-demo-user', {'plan': 'qa'}),
            child: const Text('Login as demo user'),
          ),
          const HotMapsMask(child: Text('Secret balance: ₪12,345 (masked)', style: TextStyle(fontSize: 18))),
        ]),
      );
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Cart')),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          ElevatedButton(
            onPressed: () {
              HotMaps.stage('checkout');
              HotMaps.track('purchase', {'value': 49.9});
            },
            child: const Text('Pay'),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('This label looks tappable but does nothing', style: TextStyle(fontSize: 18)),
          ),
          ElevatedButton(
            onPressed: () => throw StateError('Demo Flutter error from the cart screen'),
            child: const Text('Throw error'),
          ),
          ElevatedButton(
            onPressed: () => HotMaps.networkError('GET', 'https://api.example.com/cart?id=1', 500, 840),
            child: const Text('Report network error'),
          ),
          ElevatedButton(
            // Blocks the UI isolate for 7s — the freeze (ANR) watchdog reports it.
            onPressed: () => sleep(const Duration(seconds: 7)),
            child: const Text('Freeze 7s'),
          ),
          Text('Platform: ${Platform.operatingSystem}'),
        ]),
      );
}
