#pragma once
#include "Form.hpp"
#include <MatrixWindow/Window.hpp>

namespace Matrix::Runtime {
// Adapts platform events to the legacy game's form contract. Mouse coordinates
// are converted once, to drawable pixels; fractional wheel steps accumulate.
// Text/composition/resize/close remain with the owner because CForm has no such
// handlers. The return value tells the owner whether this adapter handled it.
class FormEvents {
    float wheel_ = 0;
public:
    bool dispatch(CForm& form, const Windowing::Event& event, const Windowing::Metrics& size);
};
}
