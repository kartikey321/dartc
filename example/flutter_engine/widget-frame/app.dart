// A screen of Flutter widgets: text, a button that counts its taps and a list.
// The VM and dartc both draw it, and the pictures are compared.
import 'package:flutter/material.dart';

void main() => runApp(const Screen());

class Screen extends StatelessWidget {
  const Screen({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      appBar: AppBar(title: const Text('A widget screen')),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Text laid out by the framework: 0123456789'),
          ),
          const CountingButton(),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: 40,
              itemBuilder: (context, i) => ListTile(
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text('Item ${i + 1}'),
                subtitle: Text('${i * i} is ${i}\u00b2'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class CountingButton extends StatefulWidget {
  const CountingButton({super.key});

  @override
  State<CountingButton> createState() => _CountingButtonState();
}

class _CountingButtonState extends State<CountingButton> {
  var taps = 0;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () => setState(() => taps++),
    child: Text(taps == 0 ? 'A button' : 'Tapped $taps'),
  );
}
